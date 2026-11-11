;;;; resizing-osd.lisp --- the window-size on-screen display.
;;;;
;;;; Port of window/onscreen-display/resizing-osd.tsx.
;;;; Run: sbcl --load lisp/resizing-osd.lisp

(load (merge-pathnames "quicklisp/setup.lisp" (user-homedir-pathname)))
(ql:quickload '(:cl-gobject-introspection :uiop) :silent t)
(load (or (uiop:getenv "DSL_KIT_LOAD")
          "/usr/local/lib/domain-specific-language-lisp/load.lisp"))
(use-package :dsl-kit)
(load (merge-pathnames "state.lisp"
                       (or *load-truename* *default-pathname-defaults*)))
(load (merge-pathnames "card-kit.lisp"
                       (or *load-truename* *default-pathname-defaults*)))
(load (merge-pathnames "layer.lisp"
                       (or *load-truename* *default-pathname-defaults*)))

(define-introspection-namespaces
  (gtk "Gtk" "4.0"))

(defparameter *style-path*
  (merge-pathnames "osd-style.css"
                   (or *load-truename* *default-pathname-defaults*)))

(run-layer-application
 "org.example.resizing-osd"
 (lambda (application) (make-resizing-osd application))
 :quit-after-ms 1433
 :css-file *style-path*)
