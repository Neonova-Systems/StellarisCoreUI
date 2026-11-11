;;;; Filesystem card pilot: AGS `card/data-stream/filesystem-info.tsx` rendered
;;;; from SBCL with GTK4 through GObject Introspection.
;;;;
;;;; Additive migration: the AGS card is untouched. Rollback is
;;;; `git rm lisp/filesystem-window.lisp`.
;;;;
;;;; Run: sbcl --load lisp/filesystem-window.lisp
;;;; CSS: sass --no-source-map style.scss lisp/style.css

(load (merge-pathnames "quicklisp/setup.lisp" (user-homedir-pathname)))
(ql:quickload '(:cl-gobject-introspection :uiop) :silent t)
(load (or (uiop:getenv "DSL_KIT_LOAD")
          "/usr/local/lib/domain-specific-language-lisp/load.lisp"))
(use-package :dsl-kit)
(load (merge-pathnames "support.lisp"
                       (or *load-truename* *default-pathname-defaults*)))

(define-introspection-namespaces
  (gtk "Gtk" "4.0")
  (glib "GLib" "2.0"))

(defparameter *asset-dir*
  (merge-pathnames #P"../assets/"
                   (or *load-truename* *default-pathname-defaults*)))

(defparameter *style-path*
  (merge-pathnames "style.css"
                   (make-pathname :name nil :type nil
                                  :defaults *load-truename*)))

(defparameter *data-grid-paths*
  (list (namestring (merge-pathnames "DataGrid-variant1.svg" *asset-dir*))
        (namestring (merge-pathnames "DataGrid-variant2.svg" *asset-dir*))
        (namestring (merge-pathnames "DataGrid-variant3.svg" *asset-dir*))))

;;;; --- data columns -------------------------------------------------------

(defun field-pairs ()
  `(("FILESYSTEM NAME" . ,(run-command "lsblk -f | grep root | tr -s ' ' | cut -d ' ' -f 2"))
    ("TOTAL SIZE & FREE SPACE" . ,(run-command "df -H / | tr -s ' ' | cut -d ' ' -f 2,4 | sed 1d"))
    ("USED SPACE & PERCENTAGE" . ,(run-command "df -H / | tr -s ' ' | cut -d ' ' -f 3,5 | sed 1d"))
    ("MOUNTPOINT" . ,(run-command "df -H -a -t $(lsblk -f | grep root | tr -s ' ' | cut -d ' ' -f 2) | tr -s ' ' | cut -d ' ' -f 6 | paste -d ' ' -s | sed 's/Mounted //'"))))

(defun field-pairs-2 ()
  `(("UUID & LABEL" . ,(run-command "lsblk -l -no UUID,LABEL,NAME | sed '/^[[:space:]]*$/d' | tr -s ' ' | sed '/^ /d' | column | head -n2"))))

(defun field-pairs-3 ()
  `(("FILESYSTEM OPTIONS" . ,(run-command "findmnt -n -o OPTIONS,TARGET -l -t btrfs | tr -s ' '"))))

(defun extended-blocks ()
  `(("MOUNTS" . ,(run-command-raw "findmnt -l -t btrfs,vfat,proc,efivarfs,tmpfs | head -n 13"))
    ("BLOCK DEVICES" . ,(run-command-raw "lsblk -a --list"))))

;;;; --- data grid cycle ----------------------------------------------------

(defun start-data-grid-cycle (picture paths)
  "Swap PICTURE between PATHS every second, like the AGS interval."
  (let ((index 0))
    (add-repeating-timeout
     1000
     (lambda ()
       (setf index (mod (1+ index) (length paths)))
       (call-introspection-method picture 'set-filename (nth index paths))))))

;;;; --- widgets ------------------------------------------------------------

(defun make-entry (parent entry-name entry-value
                   &key important copyable (font-size nil))
  "NAME: over VALUE, the shape of helper/create-entry-content.tsx."
  (let ((row (with-introspection-box (row parent gtk) :vertical :spacing 1)))
    (let ((name-row (with-introspection-box (name-row row gtk)
                      :horizontal :spacing 2)))
      (set-introspection-property name-row 'halign (gir:nget gtk "Align" :start))
      (when important
        (append-introspection-children
         name-row
         (make-introspection-image gtk
                                   (namestring (merge-pathnames
                                                "ornament/ornament5.svg"
                                                *asset-dir*))
                                   :pixel-size 9
                                   :css-class "filter-bright")))
      (append-introspection-children
       name-row
       (with-introspection-label (name-label gtk (format nil "~a:" entry-name))
         :halign :start
         :css-classes '("alt-start-animation"))))
    (let ((value-row (with-introspection-box (value-row row gtk)
                       :horizontal :spacing 4)))
      (set-introspection-property value-row 'halign (gir:nget gtk "Align" :start))
      (let ((value-label
              (with-introspection-label (value-label gtk (or entry-value ""))
                :halign :start
                :css-classes (if copyable
                                 '("value" "start-animation" "copyable")
                                 '("value" "start-animation")))))
        (set-introspection-property value-label 'hexpand t)
        (when font-size
          (gir:invoke (value-label 'add-css-class)
                      (format nil "entry-font-~a" font-size)))
        (when copyable
          (let ((gesture (gir:invoke (gtk "GestureClick" 'new))))
            (connect-introspection-signal
             gesture "pressed"
             (lambda (&rest arguments)
               (declare (ignore arguments))
               (let* ((display (gir:invoke (gtk "Display" 'get-default)))
                      (clipboard (gir:invoke (display 'get-clipboard))))
                 (gir:invoke (clipboard 'set-text) (or entry-value "")))))
            (gir:invoke (value-label 'add-controller) gesture)))
        (append-introspection-children value-row value-label)))
    row))

(defun make-panel (parent)
  (let ((panel (with-introspection-box (panel parent gtk)
                 :horizontal :css-class "panel")))
    (let ((indicator (with-introspection-box (indicator panel gtk) :horizontal)))
      (set-introspection-property indicator 'width-request 5)
      (gir:invoke (indicator 'add-css-class) "panel-active"))
    (let ((overlay (with-introspection-box (overlay panel gtk) :horizontal)))
      (let ((content (with-introspection-box (content overlay gtk)
                       :horizontal :spacing 5 :css-class "content")))
        (append-introspection-children
         content
         (make-introspection-image gtk
                                   (namestring (merge-pathnames
                                                "decoration.svg" *asset-dir*))
                                   :pixel-size 16)
         (with-introspection-label (title gtk "FILESYSTEM") :halign :start))
        (let ((spacer (with-introspection-box (spacer content gtk) :horizontal)))
          (set-introspection-property spacer 'hexpand t))))
    panel))

;;;; --- graphs -------------------------------------------------------------

(defparameter *graph-box* nil)
(defparameter *memory-sparkline* nil)
(defparameter *read-sparkline* nil)
(defparameter *write-sparkline* nil)

(defun start-graph-timers ()
  (add-repeating-timeout
   1000
   (lambda ()
     (run-command-async
      "awk '/^MemTotal:/ { total=$2 } /^MemAvailable:/ { avail=$2 } END { if (total > 0) printf \"%.2f\\n\", (total - avail) / total }' /proc/meminfo"
      (lambda (output)
        (let ((value (ignore-errors (read-from-string output))))
          (when (and *memory-sparkline* (numberp value))
            (sparkline-push *memory-sparkline* (float value 1.0d0) 20)
            (sparkline-redraw *memory-sparkline*)))))))
  (add-repeating-timeout
   1000
   (lambda ()
     (run-command-async
      (format nil "python ~a"
              (namestring (merge-pathnames
                           "../scripts/read_ratio.py"
                           (or *load-truename* *default-pathname-defaults*))))
      (lambda (output)
        (let ((value (ignore-errors (read-from-string output))))
          (when (and *read-sparkline* (numberp value))
            (sparkline-push *read-sparkline* (float value 1.0d0) 40)
            (sparkline-redraw *read-sparkline*)))))))
  (add-repeating-timeout
   1000
   (lambda ()
     (run-command-async
      (format nil "python ~a"
              (namestring (merge-pathnames
                           "../scripts/write_ratio.py"
                           (or *load-truename* *default-pathname-defaults*))))
      (lambda (output)
        (let ((value (ignore-errors (read-from-string output))))
          (when (and *write-sparkline* (numberp value))
            (sparkline-push *write-sparkline* (float value 1.0d0) 40)
            (sparkline-redraw *write-sparkline*))))))))

(defun make-graph-area (parent)
  "The three graphs, hidden until the AGS FilesystemGraph state is on."
  (let ((box (with-introspection-box (box parent gtk) :horizontal)))
    (setf *graph-box* box)
    (set-introspection-property box 'visible nil)
    (with-introspection-properties (box :margin-start 7 :margin-end 7 :margin-top 10)
      (setf *memory-sparkline*
            (make-sparkline-widget box "MEMORY USAGE" 0.7 0.8 8.3 13))
      (setf *read-sparkline*
            (make-sparkline-widget box "READ OPERATION" 1.0 0.8 8.3 13))
      (setf *write-sparkline*
            (make-sparkline-widget box "WRITE OPERATION" 1.0 0.8 8.3 13)))
    box))

(defun poll-graph-state ()
  (run-command-async
   "ags request \"get FilesystemGraph\" 2>/dev/null"
   (lambda (output)
     (when *graph-box*
       (set-introspection-property *graph-box* 'visible
                                   (string= (string-downcase output) "true"))))))

;;;; --- card ---------------------------------------------------------------

(defun make-card (window)
  (let ((card (with-introspection-box (card window gtk)
                :vertical :css-class "card" :attach :set-child)))
    (with-introspection-properties
        (card :margin-start 12 :margin-end 12
              :margin-top 12 :margin-bottom 12)
      (make-panel card)
      (let ((card-content (with-introspection-box (card-content card gtk)
                            :vertical :css-class "card-content")))
        (make-graph-area card-content)
        (let ((content (with-introspection-box (content card-content gtk)
                         :horizontal :css-class "content")))
          (set-introspection-property content 'hexpand nil)
          (let ((left (with-introspection-box (left content gtk) :vertical)))
            (set-introspection-property left 'hexpand t)
            ;; Four entries side by side.
            (let ((row (with-introspection-box (row left gtk)
                         :horizontal :spacing 10 :css-class "entry")))
              (set-introspection-property row 'halign (gir:nget gtk "Align" :fill))
              (dolist (pair (field-pairs))
                (make-entry row (car pair) (cdr pair)
                            :copyable (not (string= (car pair) "FILESYSTEM NAME")))))
            ;; UUID and options, smaller type.
            (let ((uuid-row (with-introspection-box (uuid-row left gtk)
                              :vertical :spacing 8 :css-class "entry")))
              (set-introspection-property uuid-row 'halign
                                          (gir:nget gtk "Align" :fill))
              (dolist (pair (field-pairs-2))
                (make-entry uuid-row (car pair) (cdr pair)
                            :important t :copyable t :font-size 8)))
            (let ((options-row (with-introspection-box (options-row left gtk)
                                 :vertical :spacing 8 :css-class "entry")))
              (set-introspection-property options-row 'halign
                                          (gir:nget gtk "Align" :fill))
              (dolist (pair (field-pairs-3))
                (make-entry options-row (car pair) (cdr pair)
                            :important t :copyable t :font-size 8))))
          ;; Cycling data grid.
          (let ((picture (make-introspection-picture
                          gtk (first *data-grid-paths*) :content-fit :contain)))
            (set-introspection-property picture 'can-shrink nil)
            (append-introspection-children content picture)
            (start-data-grid-cycle picture *data-grid-paths*)))
        ;; Extended content: mounts and block devices.
        (let ((extended (with-introspection-box (extended card-content gtk)
                          :horizontal :css-class "extended-content")))
          (set-introspection-property extended 'hexpand nil)
          (set-introspection-property extended 'halign (gir:nget gtk "Align" :fill))
          (let ((scrolled (make-introspection-scrolled-window gtk
                              :min-width 100 :min-height 55)))
            (set-introspection-property scrolled 'hexpand t)
            (append-introspection-children extended scrolled)
            (let ((blocks (with-introspection-box (blocks scrolled gtk)
                            :horizontal :spacing 20 :attach :set-child)))
              (set-introspection-property blocks 'valign
                                          (gir:nget gtk "Align" :start))
              (dolist (pair (extended-blocks))
                (let ((label (with-introspection-label (label gtk (cdr pair))
                               :halign :start)))
                  (set-introspection-property label 'valign
                                              (gir:nget gtk "Align" :start))
                  (append-introspection-children blocks label))))))))
    card))

;;;; --- application --------------------------------------------------------

(define-introspection-application
    (main gtk "org.example.filesystem-card"
     :title "Filesystem card — SBCL + GTK4"
     :width 900 :height 420
     :css-file *style-path*)
    (application window)
  (load-introspection-css-data ((gir:invoke (window 'get-display))
                                (concatenate 'string
                                 ".panel-active { min-width: 5px; background-color: #3353F3; }"
                                 ".graph-title-8 { font-size: 8.3px; }"
                                 ".entry-font-8 { font-size: 8px; }")
                                gtk))
  (make-card window)
  (start-graph-timers)
  (add-repeating-timeout 800 #'poll-graph-state))

(main)
