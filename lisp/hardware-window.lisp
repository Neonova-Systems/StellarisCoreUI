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
(load (merge-pathnames "state.lisp"
                       (or *load-truename* *default-pathname-defaults*)))
(load (merge-pathnames "card-kit.lisp"
                       (or *load-truename* *default-pathname-defaults*)))

(define-introspection-namespaces
  (gtk "Gtk" "4.0")
  (glib "GLib" "2.0"))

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
        (check-type output string "shell output")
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
        (check-type output string "shell output")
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
     (check-type output string "shell output")
     (when *graph-box*
       (set-introspection-property *graph-box* 'visible
                                   (string= (string-downcase output) "true"))))))

;;;; --- card ---------------------------------------------------------------

(defun make-card-body (card window)
  (declare (ignore window))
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

;;;; --- application --------------------------------------------------------

(define-introspection-application
    (main gtk "org.example.hardware-card"
     :title "Hardware card — SBCL + GTK4"
     :width 900 :height 420
     :css-file *style-path*)
    (application window)
  (load-introspection-css-data ((gir:invoke (window 'get-display))
                                (concatenate 'string
                                 *panel-active-css*
                                 ".graph-title-8 { font-size: 8.3px; }"
                                 ".graph-title-7 { font-size: 7px; }")
                                gtk))
  (make-card window "HARDWARE" #'make-card-body)
  (start-graph-timers)
  (add-repeating-timeout 800 #'poll-graph-state))

(main)
