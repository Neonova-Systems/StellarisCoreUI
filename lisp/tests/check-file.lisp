;;;; check-file.lisp --- compile one file with warnings escalated to errors.
;;;;
;;;; The target and output paths come from CHECK_TARGET and CHECK_OUTPUT, so the
;;;; shell driver can run each file in its own SBCL process.
;;;;
;;;; COMPILE-FILE does not evaluate a file's top-level (LOAD ...) forms, so the
;;;; file's own load chain is evaluated first: only the setup forms (loads,
;;;; packages, quickloads, declamations) run, never the window definitions.
;;;; A setup step the driver already performed (quicklisp, the kit) is skipped
;;;; rather than loaded a second time, which would only add redefinition
;;;; warnings of its own.

(require :uiop)

(defun quicklisp-setup-path-p (pathname)
  (and pathname
       (search "quicklisp/setup"
               (namestring pathname))))

(defun kit-load-path-p (pathname)
  (and pathname
       (string= (pathname-name pathname) "load")
       (find-package :domain-specific-language-kit)))

(defun setup-already-present-p (form)
  "True when FORM would only reload what the driver already loaded."
  (case (car form)
    (load
     (let ((pathname (ignore-errors (eval (second form)))))
       (or (and (quicklisp-setup-path-p pathname) (find-package :ql))
           (kit-load-path-p (and pathname (pathname pathname))))))
    (ql:quickload
     (and (find-package :gir) (find-package :uiop)))
    (otherwise nil)))

(defun setup-form-p (form)
  "True when FORM is part of a file's load chain rather than its definitions."
  (and (consp form)
       (member (car form)
               '(load use-package in-package defpackage require declaim
                 eval-when ql:quickload)
               :test #'eq)))

(defun load-setup-forms (target-path)
  "Evaluate the setup forms of TARGET-PATH in order."
  (let ((*load-truename* target-path)
        (*default-pathname-defaults*
          (uiop:pathname-directory-pathname target-path)))
    (with-open-file (stream target-path)
      (loop for form = (read stream nil :eof)
            until (eq form :eof)
            when (and (setup-form-p form)
                      (not (setup-already-present-p form)))
              do (eval form)))))

(let* ((target (uiop:getenv "CHECK_TARGET"))
       (output (uiop:getenv "CHECK_OUTPUT"))
       (target-path (pathname target)))
  (unless (and target output)
    (format *error-output* "~&CHECK_TARGET and CHECK_OUTPUT must be set~%")
    (sb-ext:exit :code 2))
  ;; The load chain is dependency setup, not the target's own text: its
  ;; warnings are printed but do not fail the file, as in the kit's driver.
  (handler-case
      (load-setup-forms target-path)
    (serious-condition (condition)
      (format *error-output* "~&FAIL: loading ~a's setup forms: ~a~%"
              target condition)
      (sb-ext:exit :code 1)))
  (handler-case
      (handler-bind ((warning #'error))
        (let ((*load-pathname* target-path)
              (*default-pathname-defaults*
                (uiop:pathname-directory-pathname target-path)))
          (multiple-value-bind (fasl warnings-p failure-p)
              (compile-file target-path :output-file output)
            (declare (ignore fasl warnings-p))
            (when failure-p
              (format *error-output* "~&FAIL: ~a compiled with failures~%" target)
              (sb-ext:exit :code 1)))))
    (warning (condition)
      (format *error-output* "~&FAIL: ~a: ~a~%" target condition)
      (sb-ext:exit :code 1))
    (serious-condition (condition)
      (format *error-output* "~&FAIL: ~a: ~a~%" target condition)
      (sb-ext:exit :code 1))))
