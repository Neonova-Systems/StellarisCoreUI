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

;;;; --- cairo --------------------------------------------------------------

(cffi:load-foreign-library "libcairo.so.2")

(cffi:defcfun ("cairo_set_source_rgba" cairo-set-source-rgba) :void
  (cr :pointer) (red :double) (green :double) (blue :double) (alpha :double))
(cffi:defcfun ("cairo_set_line_width" cairo-set-line-width) :void
  (cr :pointer) (width :double))
(cffi:defcfun ("cairo_move_to" cairo-move-to) :void
  (cr :pointer) (x :double) (y :double))
(cffi:defcfun ("cairo_line_to" cairo-line-to) :void
  (cr :pointer) (x :double) (y :double))
(cffi:defcfun ("cairo_close_path" cairo-close-path) :void (cr :pointer))
(cffi:defcfun ("cairo_arc" cairo-arc) :void
  (cr :pointer) (x :double) (y :double) (radius :double)
  (angle1 :double) (angle2 :double))
(cffi:defcfun ("cairo_fill" cairo-fill) :void (cr :pointer))
(cffi:defcfun ("cairo_stroke" cairo-stroke) :void (cr :pointer))

;;;; --- shell data ---------------------------------------------------------

(defun run-command-raw (command)
  "Run COMMAND through dash and return its trimmed output, or \"-\"."
  (handler-case
      (string-trim '(#\Space #\Tab #\Newline)
                   (uiop:run-program (list "dash" "-c" command)
                                     :output :string
                                     :ignore-error-status t))
    (error () "-")))

(defun run-command (command)
  "Run COMMAND and return its output uppercased, or \"-\"."
  (string-upcase (run-command-raw command)))

;;;; --- async plumbing -----------------------------------------------------

(cffi:defcallback idle-callback :boolean ((data :pointer))
  (funcall (gir:trampoline-get-function data))
  nil)

(cffi:defcallback destroy-nothing :void ((data :pointer))
  (declare (ignore data)))

(defun add-idle (function)
  "Run FUNCTION on the main loop and return the source id."
  (gir:invoke (glib 'idle-add) 0
              (cffi:callback idle-callback)
              (gir:make-trampoline function)
              (cffi:callback destroy-nothing)))

(defun run-command-async (command callback)
  "Run COMMAND on a thread, then call CALLBACK with its output on the main loop.

mpstat takes a full second, so running it inline would freeze the window."
  (sb-thread:make-thread
   (lambda ()
     (let ((output (run-command-raw command)))
       (add-idle (lambda () (funcall callback output)))))))

(cffi:defcallback timeout-callback :boolean ((data :pointer))
  (funcall (gir:trampoline-get-function data))
  t)

(defun add-repeating-timeout (interval-ms function)
  "Call FUNCTION every INTERVAL-MS on the main loop and return the source id."
  (gir:invoke (glib 'timeout-add) 0 interval-ms
              (cffi:callback timeout-callback)
              (gir:make-trampoline function)
              (cffi:callback destroy-nothing)))

;;;; --- sparkline ----------------------------------------------------------

(defstruct sparkline
  area
  (data (make-array 0 :adjustable t :fill-pointer 0))
  (threshold 0.7d0)
  (line-width 0.9d0))

(defun sparkline-latest (sparkline)
  (let ((data (sparkline-data sparkline)))
    (if (plusp (length data)) (aref data (1- (length data))) 0.0d0)))

(defun sparkline-push (sparkline value max-points)
  "Append VALUE, keeping at most MAX-POINTS of history."
  (let ((data (sparkline-data sparkline)))
    (vector-push-extend value data)
    (when (> (length data) max-points)
      (let* ((total (length data))
             (trimmed (make-array max-points :adjustable t :fill-pointer max-points)))
        (dotimes (index max-points)
          (setf (aref trimmed index)
                (aref data (+ index (- total max-points)))))
        (setf (sparkline-data sparkline) trimmed)))))

(defun draw-grid (cr width height red green blue)
  (let ((spacing 7.0d0))
    (cairo-set-source-rgba cr red green blue 0.1d0)
    (loop for x from 0.0d0 below (float width 1.0d0) by spacing
          do (loop for y from 0.0d0 below (float height 1.0d0) by spacing
                   do (cairo-arc cr x y 1.0d0 0.0d0 (* 2.0d0 pi))
                      (cairo-fill cr)))))

(defun render-sparkline (sparkline cr width height)
  (let* ((data (sparkline-data sparkline))
         (count (length data))
         (critical (>= (sparkline-latest sparkline) (sparkline-threshold sparkline)))
         (red (if critical 0.2d0 0.102d0))
         (green (if critical 0.325d0 0.224d0))
         (blue (if critical 0.953d0 0.929d0))
         (chart-height (float height 1.0d0))
         (chart-width (float width 1.0d0))
         (segment (if (> count 1) (/ chart-width (float (1- count) 1.0d0)) 0.0d0)))
    (draw-grid cr width height red green blue)
    (when (plusp count)
      ;; Filled area under the line.
      (cairo-set-source-rgba cr red green blue 0.17d0)
      (cairo-move-to cr 0.0d0 chart-height)
      (cairo-line-to cr 0.0d0 (* chart-height (- 1.0d0 (aref data 0))))
      (loop for index from 1 below count
            do (cairo-line-to cr (* segment (float index 1.0d0))
                              (* chart-height (- 1.0d0 (aref data index)))))
      (cairo-line-to cr chart-width chart-height)
      (cairo-close-path cr)
      (cairo-fill cr)
      ;; The line itself.
      (cairo-set-source-rgba cr red green blue 1.0d0)
      (cairo-set-line-width cr (sparkline-line-width sparkline))
      (cairo-move-to cr 0.0d0 (* chart-height (- 1.0d0 (aref data 0))))
      (loop for index from 1 below count
            do (cairo-line-to cr (* segment (float index 1.0d0))
                              (* chart-height (- 1.0d0 (aref data index)))))
      (cairo-stroke cr))))

(cffi:defcallback draw-sparkline :void
    ((area :pointer) (cr :pointer) (width :int) (height :int) (data :pointer))
  (declare (ignore area))
  (let ((sparkline (gir:trampoline-get-function data)))
    (render-sparkline sparkline cr width height)))

(defun make-sparkline-widget (parent title threshold line-width font-size height)
  "A titled sparkline, the shape of helper/create-graph.tsx."
  (let* ((container (with-introspection-box (container parent gtk)
                      :horizontal :css-class "graph-container"))
         (separator (with-introspection-box (separator container gtk)
                      :horizontal :css-class "separator"))
         (column (with-introspection-box (column container gtk) :vertical))
         (label (with-introspection-label (label gtk title) :halign :start))
         (area (gir:invoke (gtk "DrawingArea" 'new)))
         (sparkline (make-sparkline :area area
                                    :threshold (float threshold 1.0d0)
                                    :line-width (float line-width 1.0d0))))
    (declare (ignore separator))
    (set-introspection-property container 'halign (gir:nget gtk "Align" :fill))
    (gir:invoke (label 'add-css-class)
                (format nil "graph-title-~a" (round font-size)))
    (set-introspection-property area 'hexpand t)
    (set-introspection-property area 'content-height height)
    (gir:invoke (area 'add-css-class) "graph")
    (append-introspection-children column label area)
    (gir:invoke (area 'set-draw-func)
                (cffi:callback draw-sparkline)
                (gir:make-trampoline sparkline)
                (cffi:callback destroy-nothing))
    sparkline))

(defun sparkline-redraw (sparkline)
  (call-introspection-method (sparkline-area sparkline) 'queue-draw))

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
