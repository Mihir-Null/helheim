;;; helheim-quarto-test.el --- Tests for helheim-quarto -*- lexical-binding: t -*-
;;; Commentary:
;;
;; Run from the repository root:
;;
;;   bash test/run-ert.sh helheim-quarto
;;
;; Loads user-lisp/helheim/06-languages/quarto/helheim-quarto.el as
;; init.el does, through freshly generated autoloads, with nothing
;; installed (`helheim-package-manager' nil).  The tests that open a .qmd
;; need quarto-mode, polymode and poly-markdown on the load path; the
;; render and preview tests need the `quarto' program.
;;
;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'hel)
(require 'helheim-setup)
;; Like an installed package's autoloads: yaml-mode is known before polymode.
(require 'yaml-mode nil t)

(defvar helheim-package-manager)
(defvar hel-state)
(defvar polymode-eval-region-function)
(defvar poly-quarto-mode-map)
(defvar quarto-mode--preview-process)
(declare-function hel-switch-state "hel-core")
(declare-function pm-switch-to-buffer "polymode-core")
(declare-function +polymode-chunk-buffer-p "helheim-quarto-lib")
(declare-function helheim-quarto-stop-preview "helheim-quarto-lib")

(defconst helheim-quarto-test--modules
  (expand-file-name "../user-lisp/helheim/"
                    (file-name-directory (or load-file-name buffer-file-name)))
  "Directory of the Helheim modules.")

(defvar helheim-quarto-test--load-error nil
  "The error signalled while the module was loading, if any.")

(condition-case err
    (let ((helheim-package-manager nil)
          (dir (make-temp-file "helheim-autoloads" t)))
      (let ((autoloads (expand-file-name "autoloads.el" dir))
            (inhibit-message t))
        (loaddefs-generate
         (list (expand-file-name "06-languages/quarto"
                                 helheim-quarto-test--modules))
         autoloads nil nil nil t)
        (add-to-list 'load-path dir)
        (load autoloads nil t))
      (load (expand-file-name "00-core/helheim-lib.el"
                              helheim-quarto-test--modules)
            nil t)
      (load (expand-file-name "06-languages/markdown/helheim-markdown.el"
                              helheim-quarto-test--modules)
            nil t)
      (load (expand-file-name "06-languages/quarto/helheim-quarto.el"
                              helheim-quarto-test--modules)
            nil t))
  (error (setq helheim-quarto-test--load-error err)))

(defconst helheim-quarto-test--document
  "---
title: \"Test\"
format: html
---

Some *prose* here.

```{python}
x = 1 + 1
print(x)
```

More text.
"
  "A small Quarto document.")

(defun helheim-quarto-test--ready ()
  "Fail the current test when the module did not load."
  (when helheim-quarto-test--load-error
    (ert-fail (list "loading helheim-quarto failed"
                    helheim-quarto-test--load-error))))

(defun helheim-quarto-test--polymode ()
  "Skip the current test without quarto-mode."
  (helheim-quarto-test--ready)
  (unless (locate-library "quarto-mode")
    (ert-skip "quarto-mode is not installed"))
  (require 'quarto-mode))

(defmacro helheim-quarto-test--with-document (&rest body)
  "Visit `helheim-quarto-test--document' in a temporary directory, run BODY."
  (declare (indent 0))
  `(let* ((dir (make-temp-file "helheim-quarto" t))
          (file (expand-file-name "doc.qmd" dir)))
     (with-temp-file file (insert helheim-quarto-test--document))
     (let ((buffer (find-file-noselect file)))
       (unwind-protect
           (with-current-buffer buffer
             (font-lock-ensure)
             ,@body)
         (let ((kill-buffer-query-functions nil))
           (when (buffer-live-p buffer)
             (with-current-buffer buffer (set-buffer-modified-p nil))
             (kill-buffer buffer)))
         (delete-directory dir t)))))

(defun helheim-quarto-test--goto (text)
  "Move to the end of TEXT and into the buffer polymode shows there."
  (goto-char (point-min))
  (search-forward text)
  (pm-switch-to-buffer)
  (set-buffer (window-buffer)))

;;; Loading

(ert-deftest helheim-quarto-loads ()
  (helheim-quarto-test--ready)
  (should (featurep 'helheim-quarto))
  (should (keymapp helheim-quarto-map))
  (should (advice-member-p #'+polymode-chunk-buffer-p 'helheim-lsp)))

;;; Opening a document

(ert-deftest helheim-quarto-qmd-opens-in-poly-quarto-mode ()
  (helheim-quarto-test--polymode)
  (helheim-quarto-test--with-document
    (should (bound-and-true-p poly-quarto-mode))
    (should (derived-mode-p 'markdown-mode))))

(ert-deftest helheim-quarto-chunk-gets-its-language-mode ()
  (helheim-quarto-test--polymode)
  (helheim-quarto-test--with-document
    (save-window-excursion
      (switch-to-buffer (current-buffer))
      (helheim-quarto-test--goto "x = 1")
      (should (derived-mode-p 'python-base-mode))
      (should (buffer-base-buffer)))))

(ert-deftest helheim-quarto-no-language-server-in-chunks ()
  "`helheim-lsp' does nothing in a chunk, and runs in the prose."
  (helheim-quarto-test--polymode)
  (require 'eglot)                      ; before its functions are replaced
  (let (started)
    (cl-letf (((symbol-function 'eglot-ensure)
               (lambda () (push (current-buffer) started)))
              ((symbol-function 'eglot--lookup-mode) #'always)
              ((symbol-function 'helheim-eglot-ensure)
               (lambda () (push (current-buffer) started))))
      ;; `featurep' does not see a let-bound `features'.
      (let ((had (featurep 'helheim-eglot)))
        (provide 'helheim-eglot)
        (unwind-protect
            (helheim-quarto-test--with-document
              (save-window-excursion
                (switch-to-buffer (current-buffer))
                (helheim-lsp)
                (should (equal started (list (current-buffer))))
                (helheim-quarto-test--goto "x = 1")
                (should (+polymode-chunk-buffer-p))
                (helheim-lsp)
                (should (= (length started) 1))))
          (unless had
            (setq features (delq 'helheim-eglot features))))))))

(ert-deftest helheim-quarto-front-matter-mode ()
  (helheim-quarto-test--polymode)
  (unless (or (fboundp 'yaml-mode)
              (and (require 'treesit nil t) (treesit-available-p)
                   (treesit-ready-p 'yaml t)))
    (ert-skip "neither yaml-mode nor the YAML grammar is installed"))
  (helheim-quarto-test--with-document
    (save-window-excursion
      (switch-to-buffer (current-buffer))
      (helheim-quarto-test--goto "format")
      (should (memq major-mode '(yaml-mode yaml-ts-mode))))))

;;; Evaluation

(ert-deftest helheim-quarto-chunk-evaluates-through-code-cells ()
  (helheim-quarto-test--polymode)
  (unless (locate-library "code-cells")
    (ert-skip "code-cells is not installed"))
  (helheim-quarto-test--with-document
    (save-window-excursion
      (switch-to-buffer (current-buffer))
      (helheim-quarto-test--goto "x = 1")
      (should (eq polymode-eval-region-function #'+polymode-chunk-eval))
      (let (sent)
        (cl-letf (((symbol-function 'code-cells-eval)
                   (lambda (beg end) (push (buffer-substring beg end) sent))))
          (polymode-eval-region-or-chunk))
        (should (equal sent '("x = 1 + 1\nprint(x)\n")))))))

;;; Keys

(ert-deftest helheim-quarto-local-leader-keys ()
  (helheim-quarto-test--polymode)
  (helheim-quarto-test--with-document
    (hel-mode 1)
    (hel-switch-state 'normal)
    (should (eq (key-binding (kbd ", e")) 'polymode-eval-region-or-chunk))
    (should (eq (key-binding (kbd ", q p")) 'quarto-preview))
    (should (eq (key-binding (kbd "] c")) 'polymode-next-chunk))))

;;; Hel state (hel-collection's polymode file)

(ert-deftest helheim-quarto-hel-state-crosses-chunks ()
  (helheim-quarto-test--polymode)
  (unless (locate-library "hel-collection")
    (ert-skip "hel-collection is not installed"))
  (require 'hel-collection)
  (unless (ignore-errors (hel-collection-init 'polymode) t)
    (ert-skip "this hel-collection has no polymode file"))
  (hel-mode 1)
  (helheim-quarto-test--with-document
    (save-window-excursion
      (switch-to-buffer (current-buffer))
      (helheim-quarto-test--goto "prose")
      (hel-switch-state 'insert)
      (helheim-quarto-test--goto "x = 1")
      (should (buffer-base-buffer))
      (should (eq hel-state 'insert)))))

;;; Quarto

(ert-deftest helheim-quarto-preview-starts-and-stops ()
  (helheim-quarto-test--polymode)
  (unless (executable-find "quarto")
    (ert-skip "quarto is not on PATH"))
  (helheim-quarto-test--with-document
    (let ((quarto-preview-display-buffer nil))
      (quarto-preview))
    (should (process-live-p quarto-mode--preview-process))
    (helheim-quarto-stop-preview)
    (should-not (process-live-p quarto-mode--preview-process))
    (when (get-buffer "*quarto-preview*")
      (kill-buffer "*quarto-preview*"))))

;; Without Python chunks: Quarto would need Jupyter for those.
(ert-deftest helheim-quarto-render-writes-html ()
  (helheim-quarto-test--polymode)
  (unless (executable-find "quarto")
    (ert-skip "quarto is not on PATH"))
  (let* ((dir (make-temp-file "helheim-quarto" t))
         (file (expand-file-name "plain.qmd" dir))
         (html (expand-file-name "plain.html" dir)))
    (with-temp-file file (insert "---\ntitle: \"Plain\"\n---\n\nHello *world*.\n"))
    (let ((buffer (find-file-noselect file)))
      (unwind-protect
          (with-current-buffer buffer
            (polymode-export "quarto" "html")
            (with-timeout (120 (ert-fail "quarto render took over 2 minutes"))
              (while (not (file-exists-p html))
                (accept-process-output nil 0.5)))
            (should (file-exists-p html)))
        (kill-buffer buffer)
        (delete-directory dir t)))))

;;; helheim-quarto-test.el ends here
