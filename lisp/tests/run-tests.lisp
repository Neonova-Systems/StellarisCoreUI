;;;; run-tests.lisp --- load the kit, the framework, and the state suite.

(let* ((tests-directory
         (make-pathname :name nil :type nil :version nil
                        :defaults *load-truename*))
       (lisp-directory (merge-pathnames "../" tests-directory))
       (kit-directory (merge-pathnames "../domain-specific-language-lisp/"
                                       lisp-directory)))
  (load (merge-pathnames "quicklisp/setup.lisp" (user-homedir-pathname)))
  (funcall (read-from-string "ql:quickload")
           (list :cl-gobject-introspection :uiop) :silent t)
  (load (merge-pathnames "load.lisp" kit-directory))
  (load (merge-pathnames "framework.lisp" tests-directory))
  (load (merge-pathnames "state-tests.lisp" tests-directory)))

(ags-tests:report-and-exit)
