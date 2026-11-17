;;;; support.lisp --- shared plumbing for the Lisp card pilots.
;;;;
;;;; Loaded by the card windows after the kit:
;;;;
;;;;   (load (merge-pathnames "support.lisp" *load-truename*))
;;;;
;;;; It carries the pieces more than one card needs: async shell commands that
;;;; do not block the GTK main loop, repeating timers, and the cairo sparkline
;;;; used by the hardware and filesystem cards.

(define-introspection-namespaces
  (gtk "Gtk" "4.0")
  (glib "GLib" "2.0"))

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
(cffi:defcfun ("cairo_fill" cairo-fill) :void (cr :pointer))
(cffi:defcfun ("cairo_fill_preserve" cairo-fill-preserve) :void (cr :pointer))
(cffi:defcfun ("cairo_arc" cairo-arc) :void
  (cr :pointer) (x :double) (y :double) (radius :double)
  (angle1 :double) (angle2 :double))
(cffi:defcfun ("cairo_stroke" cairo-stroke) :void (cr :pointer))

(cffi:defcfun ("g_type_from_name" g-type-from-name) :size (name :string))

;;;; --- shell data ---------------------------------------------------------

(defun run-command-raw (command)
  "Run COMMAND through dash and return its trimmed output, or \"-\"."
  (check-type command string "a shell command string")
  (handler-case
      (string-trim '(#\Space #\Tab #\Newline)
                   (uiop:run-program (list "dash" "-c" command)
                                     :output :string
                                     :ignore-error-status t))
    (error () "-")))

(defun run-command (command)
  "Run COMMAND and return its output uppercased, or \"-\"."
  (check-type command string "a shell command string")
  (string-upcase (run-command-raw command)))

;;;; --- async plumbing -----------------------------------------------------

(defparameter *trampoline-lock* (sb-thread:make-mutex :name "trampoline")
  "Guards gir:*trampolines*, which is a plain hash table.

add-idle runs on worker threads, so two threads can create a trampoline at
once. Without the lock an entry can be lost and the callback then calls NIL.")

(defun make-trampoline (function)
  (check-type function function "a callback function")
  (sb-thread:with-mutex (*trampoline-lock*)
    (gir:make-trampoline function)))

(defun trampoline-function (pointer)
  (sb-thread:with-mutex (*trampoline-lock*)
    (gir:trampoline-get-function pointer)))

(cffi:defcallback idle-callback :boolean ((data :pointer))
  (funcall (trampoline-function data))
  nil)

(cffi:defcallback destroy-nothing :void ((data :pointer))
  (declare (ignore data)))

(defun add-idle (function)
  "Run FUNCTION on the main loop and return the source id."
  (gir:invoke (glib 'idle-add) 0
              (cffi:callback idle-callback)
              (make-trampoline function)
              (cffi:callback destroy-nothing)))

(defun run-command-async (command callback)
  "Run COMMAND on a thread, then call CALLBACK with its output on the main loop.

Commands such as mpstat take a full second, so running them inline would
freeze the window."
  (check-type command string "a shell command string")
  (check-type callback function "a callback function")
  (sb-thread:make-thread
   (lambda ()
     (let ((output (run-command-raw command)))
       (add-idle (lambda () (funcall callback output)))))))

(cffi:defcallback timeout-callback :boolean ((data :pointer))
  (funcall (trampoline-function data))
  t)

(cffi:defcallback timeout-once-callback :boolean ((data :pointer))
  (funcall (trampoline-function data))
  nil)

(defun add-timeout (delay-ms function)
  "Call FUNCTION once after DELAY-MS on the main loop and return the source id."
  (check-type delay-ms integer "a delay in milliseconds")
  (check-type function function "a callback function")
  (gir:invoke (glib 'timeout-add) 0 delay-ms
              (cffi:callback timeout-once-callback)
              (make-trampoline function)
              (cffi:callback destroy-nothing)))

(defun add-repeating-timeout (interval-ms function)
  "Call FUNCTION every INTERVAL-MS on the main loop and return the source id."
  (check-type interval-ms integer "an interval in milliseconds")
  (check-type function function "a callback function")
  (gir:invoke (glib 'timeout-add) 0 interval-ms
              (cffi:callback timeout-callback)
              (make-trampoline function)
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
                (make-trampoline sparkline)
                (cffi:callback destroy-nothing))
    sparkline))

(defun sparkline-redraw (sparkline)
  (call-introspection-method (sparkline-area sparkline) 'queue-draw))
