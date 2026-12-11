;;; helheim-snippets-test.el --- Snippets in the completion menu -*- lexical-binding: t; -*-

(require 'ert)
(require 'cl-lib)
(require 'hel)
(require 'helheim-setup)

(defvar helheim-package-manager)
(defvar helheim-snippets-trigger)
(defvar helheim-snippets-completion)
(defvar corfu-auto-trigger)
(defvar yas-snippet-dirs)
(declare-function helheim-yas-setup-capf "helheim-snippets")
(declare-function helheim-yas-capf "helheim-snippets-lib")
(declare-function helheim-yas-trigger-capf "helheim-snippets-lib")
(declare-function yas-define-snippets "yasnippet")
(declare-function yas-minor-mode "yasnippet")
(declare-function helheim-snippets-test-mode nil)

(defconst helheim-snippets-test--available
  (and (locate-library "yasnippet") (locate-library "yasnippet-capf")
       (locate-library "cape") t))

(defvar helheim-root-directory
  (file-name-as-directory (make-temp-file "helheim-snippets-test" t))
  "A scratch config directory: the module creates snippets/ in it.")

(when helheim-snippets-test--available
  (require 'yasnippet) ; Installed packages' autoloads are absent in batch.
  (let ((helheim-package-manager nil))
    (require 'helheim-snippets))
  (require 'cape)
  (load "helheim-snippets-lib" nil t)
  (define-derived-mode helheim-snippets-test-mode prog-mode "Snippets-Test")
  (yas-define-snippets 'helheim-snippets-test-mode
                       '(("defun" "(defun $1 ())" "defun")
                         ("defvar" "(defvar $1)" "defvar"))))

(defun helheim-snippets-test--capfs ()
  "The snippet completion functions of this buffer, in order."
  (cl-remove-if-not (lambda (f) (memq f '(helheim-yas-capf helheim-yas-trigger-capf)))
                    completion-at-point-functions))

(defun helheim-snippets-test--candidates (capf text)
  "Insert TEXT in a snippet buffer; return what CAPF completes there."
  (with-temp-buffer
    (helheim-snippets-test-mode)
    (yas-minor-mode 1)
    (insert text)
    (pcase (funcall capf)
      (`(,beg ,end ,table . ,_)
       (sort (all-completions (buffer-substring beg end) table) #'string<)))))

(ert-deftest helheim-snippets-menu-follows-the-options ()
  (skip-unless helheim-snippets-test--available)
  (should (eq helheim-snippets-completion 'trigger))
  (should (eq helheim-snippets-trigger ?/))
  (with-temp-buffer
    ;; Default: only the trigger, so other completion is not shadowed.
    (helheim-yas-setup-capf)
    (should (equal (helheim-snippets-test--capfs) '(helheim-yas-trigger-capf)))
    (let ((helheim-snippets-completion 'always))
      (helheim-yas-setup-capf)
      (should (equal (helheim-snippets-test--capfs)
                     '(helheim-yas-trigger-capf helheim-yas-capf))))
    (let ((helheim-snippets-trigger nil))
      (helheim-yas-setup-capf)
      (should-not (helheim-snippets-test--capfs)))
    (let ((helheim-snippets-completion nil))
      (helheim-yas-setup-capf)
      (should-not (helheim-snippets-test--capfs)))))

(ert-deftest helheim-snippets-trigger-joins-the-corfu-triggers ()
  "The trigger is added to `corfu-auto-trigger', not put in its place."
  (skip-unless helheim-snippets-test--available)
  (let ((corfu-auto-trigger "."))
    (with-temp-buffer
      (helheim-yas-setup-capf)
      (helheim-yas-setup-capf)
      (should (equal corfu-auto-trigger "./")))
    (with-temp-buffer
      (let ((helheim-snippets-trigger ?\;))
        (helheim-yas-setup-capf)
        (should (equal corfu-auto-trigger ".;"))))
    (with-temp-buffer
      (let ((helheim-snippets-trigger nil))
        (helheim-yas-setup-capf)
        (should-not (local-variable-p 'corfu-auto-trigger))))
    (should (equal corfu-auto-trigger "."))))

(ert-deftest helheim-snippets-trigger-capf ()
  (skip-unless helheim-snippets-test--available)
  (cl-flet ((after (text) (helheim-snippets-test--candidates
                           #'helheim-yas-trigger-capf text)))
    ;; Right after the trigger: the whole list.  Then narrowed by key.
    (should (equal (after "/") '("defun" "defvar")))
    (should (equal (after "  (foo) /defu") '("defun")))
    ;; Not inside a path, a division or a comment opener.
    (should-not (after "src/de"))
    (should-not (after "a/de"))
    (should-not (after "//de"))
    (should-not (after "de"))
    (let ((helheim-snippets-trigger ?\;))
      (should (equal (after ";defv") '("defvar")))
      (should-not (after "/defv")))
    (let ((helheim-snippets-trigger nil))
      (should-not (after "/")))))

(ert-deftest helheim-snippets-general-capf-needs-a-word ()
  "In the general menu snippets never answer for an empty prefix."
  (skip-unless helheim-snippets-test--available)
  (cl-flet ((at (text) (helheim-snippets-test--candidates #'helheim-yas-capf text)))
    (should (equal (at "(defu") '("defun")))
    (should-not (at "(foo "))
    (should-not (at ""))))

(ert-deftest helheim-snippets-lib-does-not-shadow-the-module ()
  (skip-unless helheim-snippets-test--available)
  (should (featurep 'helheim-snippets-lib))
  (should (fboundp 'helheim-yas-setup-capf)))

;;; helheim-snippets-test.el ends here
