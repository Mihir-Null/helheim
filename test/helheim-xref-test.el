;;; helheim-xref-test.el --- Xref over all backends -*- lexical-binding: t; -*-

(require 'ert)
(require 'cl-lib)
(require 'xref)
(require 'helheim-lib)

(declare-function helheim-xref--create-fetcher "helheim-xref-lib")
(load "helheim-xref-lib" nil t)

(defvar helheim-xref-test--asked nil
  "Backends whose definitions were asked for, latest first.")

(cl-defmethod xref-backend-identifier-at-point
  ((_backend (head helheim-xref-test)))
  "thing")

(cl-defmethod xref-backend-definitions
  ((backend (head helheim-xref-test)) _identifier)
  (push (cadr backend) helheim-xref-test--asked)
  (pcase (cadr backend)
    ('fails (error "Server lacks the capability"))
    ('quits (signal 'quit nil))
    ('empty nil)
    ('finds (list 'a-definition))))

(defmacro helheim-xref-test--with-backends (kinds &rest body)
  "Run BODY in a buffer whose xref backends are of KINDS, in that order."
  (declare (indent 1))
  `(with-temp-buffer
     (setq helheim-xref-test--asked nil)
     (setq-local xref-backend-functions
                 (mapcar (lambda (kind) (lambda () (list 'helheim-xref-test kind)))
                         ,kinds))
     ,@body))

(ert-deftest helheim-xref-skips-failing-and-empty-backends ()
  "A backend that signals or finds nothing does not stop the search."
  (helheim-xref-test--with-backends '(fails empty finds fails)
    (let ((fetcher (helheim-xref--create-fetcher 'definitions)))
      (should (equal (funcall fetcher) '(a-definition)))
      ;; In order, and nothing after the first that succeeds.
      (should (equal helheim-xref-test--asked '(finds empty fails))))))

(ert-deftest helheim-xref-reports-when-nothing-is-found ()
  (helheim-xref-test--with-backends '(empty)
    (let ((err (should-error (helheim-xref--create-fetcher 'definitions)
                             :type 'user-error)))
      (should (equal (cadr err) "No definitions found"))))
  ;; The reason a backend gave is part of the message.
  (helheim-xref-test--with-backends '(fails empty)
    (let ((err (should-error (helheim-xref--create-fetcher 'definitions)
                             :type 'user-error)))
      (should (string-search "Server lacks the capability" (cadr err))))))

(ert-deftest helheim-xref-quit-stops-the-search ()
  (helheim-xref-test--with-backends '(quits finds)
    (should (eq (condition-case nil
                    (helheim-xref--create-fetcher 'definitions)
                  (quit 'quit))
                'quit))
    (should (equal helheim-xref-test--asked '(quits)))))

(ert-deftest helheim-xref-lib-does-not-shadow-the-module ()
  "Loading the library must not make (require \\='helheim-xref) a no-op."
  (should (featurep 'helheim-xref-lib))
  (should-not (featurep 'helheim-xref)))

;;; helheim-xref-test.el ends here
