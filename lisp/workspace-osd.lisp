;;;; workspace-osd.lisp --- the workspace on-screen display.
;;;;
;;;; Port of window/onscreen-display/workspace-info.tsx.
;;;; Run: sbcl --load lisp/workspace-osd.lisp
;;;; The HYPRLAND_PREVIOUS_WORKSPACE_ID environment variable is set by the
;;;; workspace IPC script when it spawns this process.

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
 "org.example.workspace-osd"
 (lambda (application)
   (make-workspace-osd
    application
    :previous-workspace-id (or (uiop:getenv "HYPRLAND_PREVIOUS_WORKSPACE_ID")
                               "0")))
 :quit-after-ms 1533
 :css-file *style-path*)
