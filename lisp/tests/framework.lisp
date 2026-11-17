;;;; framework.lisp --- a tiny assertion framework, no external dependency.

(defpackage #:ags-tests
  (:use #:cl #:dsl-kit)
  (:export #:assert-true
           #:assert-false
           #:assert-equal
           #:assert-signals
           #:assert-compile-warning
           #:report-and-exit
           #:*assertion-count*
           #:*failure-count*))

(in-package #:ags-tests)

(defvar *assertion-count* 0
  "How many assertions have run.")

(defvar *failure-count* 0
  "How many assertions have failed.")

(defun record-assertion (passed description)
  "Count one assertion and report it when it fails. Return PASSED."
  (incf *assertion-count*)
  (unless passed
    (incf *failure-count*)
    (format *error-output* "~&FAIL: ~a~%" description))
  passed)

(defmacro assert-true (form &optional description)
  "Assert that FORM is true."
  `(record-assertion (not (null ,form))
                     ,(or description (format nil "~s" form))))

(defmacro assert-false (form &optional description)
  "Assert that FORM is false."
  `(record-assertion (null ,form)
                     ,(or description (format nil "(not ~s)" form))))

(defmacro assert-equal (expected actual &optional description)
  "Assert that ACTUAL is EQUAL to EXPECTED."
  `(let ((expected-value ,expected)
         (actual-value ,actual))
     (record-assertion
      (equal expected-value actual-value)
      (format nil "~@[~a: ~]expected ~s, got ~s"
              ,description expected-value actual-value))))

(defmacro assert-signals (form &optional description (condition-type 'error))
  "Assert that FORM signals a condition of CONDITION-TYPE."
  `(record-assertion
    (handler-case (progn ,form nil)
      (,condition-type () t))
    (format nil "~@[~a: ~]~s signals ~a" ,description ',form ',condition-type)))

(defun compile-warning (form)
  "Compile FORM and return the first warning it signals, or NIL.

The warning is muffled so the test output stays readable; the condition object
is what the assertion inspects, not a string."
  (let ((warning nil))
    (handler-bind ((warning (lambda (condition)
                              (unless warning
                                (setf warning condition))
                              (muffle-warning condition))))
      (compile nil form))
    warning))

(defmacro assert-compile-warning (form &optional description)
  "Assert that compiling FORM signals a warning."
  `(let ((warning (compile-warning ',form)))
     (record-assertion
      (not (null warning))
      (format nil "~@[~a: ~]compiling ~s signalled no warning"
              ,description ',form))))

(defun report-and-exit ()
  "Print the assertion count and exit non-zero when anything failed."
  (format t "~&~d assertions, ~d failures~%" *assertion-count* *failure-count*)
  (finish-output)
  (sb-ext:exit :code (if (zerop *failure-count*) 0 1)))
