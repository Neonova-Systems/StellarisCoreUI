;;;; Slider test: the card-kit segmented slider, driven by a value label.
;;;;
;;;; Run: sbcl --load lisp/slider-test.lisp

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

(defparameter *the-slider* nil)
(defparameter *readout* nil)

(defun main ()
  (let* ((application
           (gir:invoke (gtk "Application" 'new) "org.example.slider-test"
                       (gir:nget (gir:ffi "Gio" "2.0")
                                 "ApplicationFlags" :default-flags)))
         (window nil))
    (gir:connect
     application "activate"
     (lambda (app)
       (declare (ignore app))
       (setf window (gir:invoke (gtk "ApplicationWindow" 'new) application))
       (set-introspection-property window 'title "Slider test")
       (set-introspection-property window 'default-width 480)
       (set-introspection-property window 'default-height 140)
       (load-introspection-css
        ((call-introspection-method window 'get-display) *style-path* gtk))
       (let ((box (with-introspection-box (box window gtk)
                    :vertical :spacing 16 :attach :set-child)))
         (with-introspection-properties (box :margin-start 20 :margin-end 20
                                             :margin-top 20 :margin-bottom 20)
           (make-panel box "PANEL TEST"
                       :tooltip "Click the panel"
                       :on-clicked (lambda () (format t "PANEL-CLICKED~%"))
                       :on-right-click (lambda () (format t "PANEL-RIGHT~%")))
           (let ((row (with-introspection-box (row box gtk) :vertical
                          :spacing 4 :css-class "entry")))
             (make-entry row "SLIDER VALUE" "0")
             (setf *readout* (gethash "SLIDER VALUE" *value-labels*)))
           (setf *the-slider*
                 (make-slider box
                              :value 40
                              :on-change
                              (lambda (percent)
                                (set-introspection-property
                                 *readout* 'label (format nil "~a%" percent)))))
           (slider-set-value *the-slider* 40 :notify t)))
       (gir:invoke (window 'show))
       (add-timeout 2000 (lambda () (format t "SLIDER-COUNT ~a~%"
                                            (segmented-slider-count *the-slider*))))))
    (gir:invoke (application 'run) nil)))

(main)
