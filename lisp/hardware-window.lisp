;;;; Hardware card pilot: AGS `card/data-stream/hardware-info.tsx` rendered from
;;;; SBCL with GTK4 through GObject Introspection.
;;;;
;;;; Additive migration: the AGS card is untouched. Rollback is
;;;; `git rm lisp/hardware-window.lisp`.
;;;;
;;;; Run: sbcl --load lisp/hardware-window.lisp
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

;;;; --- data columns -------------------------------------------------------

(defun field-pairs ()
  `(("CPU NAME" . ,(run-command "lscpu | grep 'Model name:' | awk -F: '{print $2}' | sed 's/^[ \t]*//'"))
    ("VENDOR NAME" . ,(run-command "lscpu | grep 'Vendor ID:' | awk -F: '{print $2}' | sed 's/^[ \t]*//'"))
    ("THREAD[S]/CORE & CORE[S]/SOCKET" . ,(run-command "lscpu | grep -E 'Thread\\(s\\) per core|Core\\(s\\) per socket' | awk -F: '{print $2}' | sed 's/^[ \t]*//' | paste -sd 'x' -"))
    ("GPU DEVICE NAME" . ,(run-command "glxinfo -B | grep -i 'device:' | awk -F: '{print $2}' | sed 's/(0x[0-9a-fA-F]\\+)//g' | sed 's/^[ \t]*//'"))))

(defun field-pairs-2 ()
  `(("CPU ARCHITECTURE" . ,(run-command "lscpu | grep 'Architecture:' | awk -F: '{print $2}' | sed 's/^[ \t]*//'"))
    ("CPU SCALING [MHZ]" . ,(run-command "lscpu | grep 'CPU(s) scaling MHz:' | awk -F: '{print $2}' | sed 's/^[ \t]*//'"))
    ("SOCKET[S]" . ,(run-command "lscpu | grep 'Socket(s):' | awk -F: '{print $2}' | sed 's/^[ \t]*//'"))
    ("GPU VENDOR NAME" . ,(run-command "glxinfo -B | grep -i 'vendor:' | awk -F: '{print $2}' | sed 's/^[ \t]*//'"))))

(defun field-pairs-3 ()
  `(("CPU MODES" . ,(run-command "lscpu | grep 'CPU op-mode(s):' | awk -F: '{print $2}' | sed 's/^[ \t]*//'"))
    ("CPU MAX MHZ" . ,(run-command "lscpu | grep 'CPU max MHz:' | awk -F: '{print $2}' | sed 's/^[ \t]*//'"))
    ("VIRTUALIZATION" . ,(run-command "lscpu | grep 'Virtualization:' | awk -F: '{print $2}' | sed 's/^[ \t]*//'"))
    ("VIDEO & UNIFIED MEMORY" . ,(run-command "glxinfo -B | grep -i 'memory' | awk -F: '{print $2}' | sed 's/^[ \t]*//' | paste -sd ' ' -"))))

(defun field-pairs-4 ()
  `(("BYTE ORDER" . ,(run-command "lscpu | grep 'Byte Order:' | awk -F: '{print $2}' | sed 's/^[ \t]*//'"))
    ("CPU MIN MHZ" . ,(run-command "lscpu | grep 'CPU min MHz:' | awk -F: '{print $2}' | sed 's/^[ \t]*//'"))
    ("BIOS/UEFI" . ,(run-command "inxi -M --max-wrap --color=0 | grep 'UEFI\\|BIOS' | awk '{ sub(\"K\", \"X\", $5); print $2, $3 }'"))
    ("MOTHERBOARD" . ,(run-command "inxi -M --color=0 | grep 'Mobo' | tr -s ' ' | cut -d ' ' -f 3,5"))))

;;;; --- widgets ------------------------------------------------------------

(defun make-entry (parent entry-name entry-value &key important copyable)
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

(defun make-entry-column (parent pair-list)
  (let ((column (with-introspection-box (column parent gtk)
                  :vertical :spacing 8 :css-class "entry")))
    (set-introspection-property column 'hexpand t)
    (set-introspection-property column 'halign (gir:nget gtk "Align" :fill))
    (dolist (pair pair-list)
      (make-entry column (car pair) (cdr pair)))
    column))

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
         (with-introspection-label (title gtk "HARDWARE") :halign :start))
        (let ((spacer (with-introspection-box (spacer content gtk) :horizontal)))
          (set-introspection-property spacer 'hexpand t))))
    panel))

;;;; --- graphs -------------------------------------------------------------

(defparameter *average-sparkline* nil)
(defparameter *core-sparklines* nil)
(defparameter *graph-box* nil)

(defun start-graph-timers ()
  (add-repeating-timeout
   1000
   (lambda ()
     (run-command-async
      "mpstat 1 1 | grep 'Average:' | awk '{print (100 - $NF) / 100}'"
      (lambda (output)
        (let ((value (ignore-errors (read-from-string output))))
          (when (and *average-sparkline* (numberp value))
            (sparkline-push *average-sparkline* (float value 1.0d0) 30)
            (sparkline-redraw *average-sparkline*)))))))
  (add-repeating-timeout
   2000
   (lambda ()
     (run-command-async
      "mpstat -P ALL 1 1 | awk '$2 ~ /^[0-9]+$/ {print $2, (100 - $NF) / 100}'"
      (lambda (output)
        (dolist (line (remove "" (uiop:split-string output :separator '(#\Newline))
                              :test #'string=))
          (let* ((parts (uiop:split-string line :separator '(#\Space)))
                 (core (ignore-errors (parse-integer (first parts))))
                 (value (ignore-errors (read-from-string (second parts)))))
            (when (and core value *core-sparklines*)
              (let ((sparkline (gethash core *core-sparklines*)))
                (when sparkline
                  (sparkline-push sparkline (float value 1.0d0) 20)
                  (sparkline-redraw sparkline)))))))))))

(defun make-graph-area (parent)
  "The graph block, hidden until the AGS HardwareGraph state is on."
  (let ((box (with-introspection-box (box parent gtk) :vertical)))
    (setf *graph-box* box)
    (set-introspection-property box 'visible nil)
    (let ((average-row (with-introspection-box (average-row box gtk) :horizontal)))
      (with-introspection-properties
          (average-row :margin-start 7 :margin-end 7
                       :margin-top 10 :margin-bottom 5)
        (setf *average-sparkline*
              (make-sparkline-widget average-row "AVERAGE LOAD CPU USAGE"
                                     0.7 0.9 8.3 15))))
    (let ((core-row (with-introspection-box (core-row box gtk) :horizontal)))
      (with-introspection-properties (core-row :margin-start 7 :margin-end 7)
        (set-introspection-property core-row 'halign
                                    (gir:nget gtk "Align" :fill))
        (setf *core-sparklines* (make-hash-table))
        (let ((core-count (or (ignore-errors
                               (parse-integer (run-command-raw "nproc")))
                              4)))
          (loop for core from 0 below core-count
                do (setf (gethash core *core-sparklines*)
                         (make-sparkline-widget
                          core-row (format nil "CPU-CORE ~a" core)
                          0.7 0.9 7 15))))))
    box))

(defun poll-graph-state ()
  "Mirror the AGS HardwareGraph state, polled every 800 ms like the TSX."
  (run-command-async
   "ags request \"get HardwareGraph\" 2>/dev/null"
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
          (set-introspection-property content 'halign (gir:nget gtk "Align" :fill))
          (let ((columns (with-introspection-box (columns content gtk) :horizontal)))
            (set-introspection-property columns 'hexpand t)
            (set-introspection-property columns 'halign (gir:nget gtk "Align" :fill))
            (make-entry-column columns (field-pairs))
            (make-entry-column columns (field-pairs-2))
            (make-entry-column columns (field-pairs-3))
            (make-entry-column columns (field-pairs-4))))))
    card))

;;;; --- application --------------------------------------------------------

(define-introspection-application
    (main gtk "org.example.hardware-card"
     :title "Hardware card — SBCL + GTK4"
     :width 900 :height 420
     :css-file *style-path*)
    (application window)
  (load-introspection-css-data ((gir:invoke (window 'get-display))
                                (concatenate 'string
                                 ".panel-active { min-width: 5px; background-color: #3353F3; }"
                                 ".graph-title-8 { font-size: 8.3px; }"
                                 ".graph-title-7 { font-size: 7px; }")
                                gtk))
  (make-card window)
  (start-graph-timers)
  (add-repeating-timeout 800 #'poll-graph-state))

(main)
