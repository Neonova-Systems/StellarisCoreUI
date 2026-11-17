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
(load (merge-pathnames "card-kit.lisp"
                       (or *load-truename* *default-pathname-defaults*)))

(define-introspection-namespaces
  (gtk "Gtk" "4.0")
  (glib "GLib" "2.0"))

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
        (check-type output string "shell output")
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
        (check-type output string "shell output")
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
        (check-type output string "shell output")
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
     (check-type output string "shell output")
     (when *graph-box*
       (set-introspection-property *graph-box* 'visible
                                   (string= (string-downcase output) "true"))))))

;;;; --- card ---------------------------------------------------------------

(defun make-card-body (card window)
  (declare (ignore window))
  (progn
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
                  (append-introspection-children blocks label)))))))))

;;;; --- application --------------------------------------------------------

(define-introspection-application
    (main gtk "org.example.filesystem-card"
     :title "Filesystem card — SBCL + GTK4"
     :width 900 :height 420
     :css-file *style-path*)
    (application window)
  (load-introspection-css-data ((gir:invoke (window 'get-display))
                                (concatenate 'string
                                 *panel-active-css*
                                 ".graph-title-8 { font-size: 8.3px; }"
                                 ".entry-font-8 { font-size: 8px; }")
                                gtk))
  (make-card window "FILESYSTEM" #'make-card-body)
  (start-graph-timers)
  (add-repeating-timeout 800 #'poll-graph-state))

(main)
