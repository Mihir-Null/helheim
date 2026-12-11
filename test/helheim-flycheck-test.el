;;; helheim-flycheck-test.el --- Flycheck module -*- lexical-binding: t; -*-

(require 'ert)
(require 'cl-lib)
(require 'hel)
(require 'helheim-setup)

(defvar helheim-package-manager)
(defvar helheim-flycheck-disable-in-eglot-buffers)
(defvar flycheck-check-syntax-automatically)
(defvar eglot-managed-mode-hook)
(defvar flycheck-mode)
(defvar global-flycheck-mode)
(declare-function flycheck-mode "flycheck")

;; Flycheck is not part of every profile.  Without it, stand-ins for the few
;; names the module touches while it loads are enough for these tests.
(unless (locate-library "flycheck")
  (eval '(progn
           (define-minor-mode flycheck-mode "Stand-in for Flycheck." :lighter nil)
           (defvar global-flycheck-mode t)
           (defun global-flycheck-mode (&rest _) "Stand-in." nil)
           (defun flycheck-mode-on-safe () "Stand-in." (flycheck-mode 1))
           (defun +flycheck-setup-eldoc-h () "Stand-in." nil))
        t))

;; With Flycheck installed, test against the real thing.  `emacs -Q' has no
;; package autoloads, so load it here.
(when (locate-library "flycheck")
  (require 'flycheck))

(let ((helheim-package-manager nil)) ; Dependencies are already on the test load path.
  (require 'helheim-flycheck))

(ert-deftest helheim-flycheck-does-not-check-on-every-newline ()
  (should (equal flycheck-check-syntax-automatically
                 '(save idle-change mode-enabled))))

(ert-deftest helheim-flycheck-steps-aside-for-eglot ()
  (should (memq 'helheim-flycheck-yield-to-eglot-h eglot-managed-mode-hook))
  (cl-flet ((run-as (managed)
              (cl-letf (((symbol-function 'eglot-managed-p) (lambda () managed)))
                (run-hooks 'eglot-managed-mode-hook))))
    ;; The real `flycheck-mode-on-safe' refuses a temporary buffer.
    (cl-letf (((symbol-function 'flycheck-may-enable-mode) (lambda () t))
              (global-flycheck-mode t))
      (with-temp-buffer
        (let ((helheim-flycheck-disable-in-eglot-buffers t))
          (flycheck-mode 1)
          (run-as t)
          (should-not flycheck-mode)
          ;; Eglot let go of the buffer: Flycheck is back.
          (run-as nil)
          (should flycheck-mode))
        (let ((helheim-flycheck-disable-in-eglot-buffers nil))
          (run-as t)
          (should flycheck-mode))))))

(provide 'helheim-flycheck-test)
;;; helheim-flycheck-test.el ends here
