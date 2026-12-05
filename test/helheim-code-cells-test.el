;;; helheim-code-cells-test.el -*- lexical-binding: t -*-
;;; Commentary:
;;
;; ERT tests for user-lisp/helheim/code-cells/helheim-code-cells-lib.el.
;; Needs `code-cells', `hel' and `edit-indirect' on the load path; see
;; test/README.org for the command line.
;;
;;; Code:

(require 'ert)
(require 'python)
(require 'helheim-code-cells-lib)

(defconst helheim-code-cells-test--notebook "\
import numpy as np

# %%
x = np.arange(3)

# %% [markdown]
# # Title
#
# Some $\\alpha$ math.
#  indented

# %%
y = x * 2
"
  "A percent-format script: a preamble, a code cell, a Markdown cell and
another code cell.")

(defmacro helheim-code-cells-test--with-notebook (&rest body)
  "Run BODY in a `python-mode' buffer holding the test notebook."
  (declare (indent 0))
  `(with-temp-buffer
     (insert helheim-code-cells-test--notebook)
     (python-mode)
     (code-cells-mode)
     (transient-mark-mode)
     (goto-char (point-min))
     ,@body))

(defun helheim-code-cells-test--goto (string)
  "Move point to the start of the first occurrence of STRING."
  (goto-char (point-min))
  (search-forward string)
  (goto-char (match-beginning 0)))

(defun helheim-code-cells-test--region ()
  "Return the active region text."
  (buffer-substring-no-properties (region-beginning) (region-end)))

;;; Comment prefix round trip

(ert-deftest helheim-code-cells-test-uncomment ()
  (should (equal (+code-cells-uncomment-markdown "# a\n#\n#  b" "#")
                 "a\n\n b")))

(ert-deftest helheim-code-cells-test-uncomment-keeps-foreign-lines ()
  (should (equal (+code-cells-uncomment-markdown "# a\nb" "#")
                 "a\nb")))

(ert-deftest helheim-code-cells-test-comment ()
  (should (equal (+code-cells-comment-markdown "a\n\n b" "#")
                 "# a\n#\n#  b")))

(ert-deftest helheim-code-cells-test-round-trip ()
  (dolist (text '("# # Title\n#\n# Some $\\alpha$ math.\n#  indented"
                  "# one line"
                  "#"))
    (should (equal (+code-cells-comment-markdown
                    (+code-cells-uncomment-markdown text "#") "#")
                   text))))

(ert-deftest helheim-code-cells-test-other-prefix ()
  "Lisp modes use \";;\", as Jupytext does, and round-trip with it."
  (with-temp-buffer
    (emacs-lisp-mode)
    (let ((prefix (+code-cells-comment-prefix))
          (text ";; a\n;;\n;; b"))
      (should (equal prefix ";;"))
      (should (equal (+code-cells-uncomment-markdown text prefix) "a\n\nb"))
      (should (equal (+code-cells-comment-markdown "a\n\nb" prefix) text))))
  (with-temp-buffer
    (python-mode)
    (should (equal (+code-cells-comment-prefix) "#"))))

;;; Markdown cell detection

(ert-deftest helheim-code-cells-test-markdown-cell-p ()
  (helheim-code-cells-test--with-notebook
    (helheim-code-cells-test--goto "Some")
    (should (+code-cells-markdown-cell-p))
    (helheim-code-cells-test--goto "x = np")
    (should-not (+code-cells-markdown-cell-p))
    (helheim-code-cells-test--goto "import")
    (should-not (+code-cells-markdown-cell-p))))

;;; Folding

(ert-deftest helheim-code-cells-test-outline ()
  "Cells fold: outline comes on with the cells, and cell headings are level 1."
  (with-temp-buffer
    (insert helheim-code-cells-test--notebook)
    (python-mode)
    (let ((code-cells-mode-hook '(+code-cells-outline-maybe)))
      (code-cells-mode))
    (should outline-minor-mode)
    (helheim-code-cells-test--goto "# %% [markdown]")
    (should (outline-on-heading-p))
    (should (= (funcall outline-level) 1))))

;;; Selection

(ert-deftest helheim-code-cells-test-mark-inner-cell ()
  (helheim-code-cells-test--with-notebook
    (helheim-code-cells-test--goto "x = np")
    (+code-cells-mark-inner-cell 1)
    ;; Without the blank line that separates it from the next cell.
    (should (equal (helheim-code-cells-test--region)
                   "x = np.arange(3)\n"))
    ;; Point on the first line, like Hel's "m i f".
    (should (= (point) (region-beginning)))
    ;; A COUNT of 0 means the cell, as 1 does.
    (+code-cells-mark-inner-cell 0)
    (should (equal (helheim-code-cells-test--region)
                   "x = np.arange(3)\n"))))

(ert-deftest helheim-code-cells-test-mark-a-cell ()
  (helheim-code-cells-test--with-notebook
    (helheim-code-cells-test--goto "x = np")
    (+code-cells-mark-a-cell 1)
    (should (equal (helheim-code-cells-test--region)
                   "# %%\nx = np.arange(3)\n\n"))))

(ert-deftest helheim-code-cells-test-mark-next-cell ()
  (helheim-code-cells-test--with-notebook
    (helheim-code-cells-test--goto "x = np")
    (+code-cells-mark-next-cell 1)
    (should (string-prefix-p "# %% [markdown]"
                             (helheim-code-cells-test--region)))
    ;; Repeating moves on, because point sits on the selected cell's header.
    (+code-cells-mark-next-cell 1)
    (should (equal (helheim-code-cells-test--region) "# %%\ny = x * 2\n"))
    (should-error (+code-cells-mark-next-cell 1) :type 'user-error)))

(ert-deftest helheim-code-cells-test-mark-next-cell-past-end ()
  "A COUNT past the last cell fails without moving point or the selection."
  (helheim-code-cells-test--with-notebook
    (helheim-code-cells-test--goto "x = np")
    (+code-cells-mark-a-cell 1)
    (let ((region (list (point) (mark))))
      (should-error (+code-cells-mark-next-cell 5) :type 'user-error)
      (should (equal (list (point) (mark)) region)))))

(ert-deftest helheim-code-cells-test-mark-previous-cell ()
  (helheim-code-cells-test--with-notebook
    (helheim-code-cells-test--goto "y = x")
    (+code-cells-mark-previous-cell 2)
    (should (equal (helheim-code-cells-test--region)
                   "# %%\nx = np.arange(3)\n\n"))
    (+code-cells-mark-previous-cell 1)
    (should (equal (helheim-code-cells-test--region)
                   "import numpy as np\n\n"))
    (should-error (+code-cells-mark-previous-cell 1) :type 'user-error)))

;;; Evaluation

(defun helheim-code-cells-test--eval-text ()
  "Return the text `+code-cells-eval' sends to the REPL."
  (let* ((sent nil)
         (code-cells-eval-region-commands
          `((python-mode . ,(lambda (beg end)
                              (setq sent (buffer-substring-no-properties beg end)))))))
    (call-interactively #'+code-cells-eval)
    sent))

(ert-deftest helheim-code-cells-test-eval ()
  "A motion's selection is ignored; a linewise or extended one is used."
  (helheim-code-cells-test--with-notebook
    (helheim-code-cells-test--goto "y = x")
    (should (equal (helheim-code-cells-test--eval-text) "y = x * 2\n"))
    ;; A word, as "w" leaves selected.
    (hel-set-region (point) (+ (point) 2))
    (should (equal (helheim-code-cells-test--eval-text) "y = x * 2\n"))
    (let ((hel--extend-selection t))
      (should (equal (helheim-code-cells-test--eval-text) "y ")))
    ;; Whole lines, as "x" selects: not the cell's trailing blank line.
    (deactivate-mark)
    (helheim-code-cells-test--goto "x = np")
    (should (equal (helheim-code-cells-test--eval-text) "x = np.arange(3)\n\n"))
    (hel-set-region (pos-bol) (1+ (pos-eol)))
    (should (equal (helheim-code-cells-test--eval-text) "x = np.arange(3)\n"))))

(ert-deftest helheim-code-cells-test-jupyter-eval ()
  "Through the remap, only \"C-c C-c\" evaluates the cell."
  (let (log)
    (cl-letf (((symbol-function 'jupyter-eval-line-or-region)
               (lambda () (interactive) (push 'line log))))
      (save-window-excursion
        (helheim-code-cells-test--with-notebook
          (switch-to-buffer (current-buffer))
          (let ((map (make-sparse-keymap))
                (code-cells-eval-region-commands
                 `((python-mode . ,(lambda (&rest _) (push 'cell log))))))
            (set-keymap-parent map (current-local-map))
            ;; Jupyter's keys, and the remap from helheim-code-cells.el.
            (keymap-set map "C-c C-c" 'jupyter-eval-line-or-region)
            (keymap-set map "C-x C-e" 'jupyter-eval-line-or-region)
            (keymap-set map "<remap> <jupyter-eval-line-or-region>"
                        #'+code-cells-jupyter-eval)
            (use-local-map map)
            (helheim-code-cells-test--goto "y = x")
            (execute-kbd-macro (kbd "C-c C-c"))
            (execute-kbd-macro (kbd "C-x C-e"))
            (should (equal (reverse log) '(cell line)))))))))

(ert-deftest helheim-code-cells-test-multiple-cursors ()
  "Hel knows how to run each command with multiple cursors, without asking."
  (dolist (command '(+code-cells-mark-inner-cell +code-cells-mark-a-cell
                     +code-cells-mark-next-cell +code-cells-mark-previous-cell))
    (should (eq (get command 'multiple-cursors) t)))
  (dolist (command '(+code-cells-eval code-cells-eval code-cells-eval-and-step
                     +code-cells-edit-markdown-cell +code-cells-preview-math
                     +code-cells-math-preview-mode))
    (should (plist-member (symbol-plist command) 'multiple-cursors))
    (should-not (get command 'multiple-cursors))))

;;; Markdown editing through edit-indirect

(ert-deftest helheim-code-cells-test-edit-markdown-cell ()
  (helheim-code-cells-test--with-notebook
    (helheim-code-cells-test--goto "Some")
    (let ((parent (current-buffer)))
      (+code-cells-edit-markdown-cell)
      (unwind-protect
          (progn
            (should (equal (buffer-string)
                           "# Title\n\nSome $\\alpha$ math.\n indented"))
            (goto-char (point-max))
            (insert "\n\nNew line.")
            (edit-indirect-commit)
            (with-current-buffer parent
              (should (equal (buffer-string)
                             (replace-regexp-in-string
                              "#  indented\n"
                              "#  indented\n#\n# New line.\n"
                              helheim-code-cells-test--notebook t t)))))
        (when (bound-and-true-p edit-indirect--overlay)
          (edit-indirect-abort))))))

(ert-deftest helheim-code-cells-test-edit-unchanged-is-identity ()
  (helheim-code-cells-test--with-notebook
    (helheim-code-cells-test--goto "Some")
    (let ((parent (current-buffer)))
      (+code-cells-edit-markdown-cell)
      (edit-indirect-commit)
      (with-current-buffer parent
        (should (equal (buffer-string) helheim-code-cells-test--notebook))))))

(ert-deftest helheim-code-cells-test-edit-save-then-commit ()
  "Saving keeps the edit buffer plain; each save or commit comments once."
  (helheim-code-cells-test--with-notebook
    (helheim-code-cells-test--goto "Some")
    (let ((parent (current-buffer))
          (expected (replace-regexp-in-string
                     "#  indented\n" "#  indented\n# More.\n"
                     helheim-code-cells-test--notebook t t)))
      (+code-cells-edit-markdown-cell)
      (unwind-protect
          (progn
            (goto-char (point-max))
            (insert "\nMore.")
            (edit-indirect-save)
            (should (equal (buffer-string)
                           "# Title\n\nSome $\\alpha$ math.\n indented\nMore."))
            (with-current-buffer parent
              (should (equal (buffer-string) expected)))
            (edit-indirect-save)
            (edit-indirect-commit)
            (with-current-buffer parent
              (should (equal (buffer-string) expected))))
        (when (bound-and-true-p edit-indirect--overlay)
          (edit-indirect-abort))))))

(ert-deftest helheim-code-cells-test-edit-empty-cell ()
  "Text written into an empty cell is commented, and the cells stay apart."
  (with-temp-buffer
    (insert "# %%\nx = 1\n\n# %% [markdown]\n\n# %%\ny = 2\n")
    (python-mode)
    (code-cells-mode)
    (helheim-code-cells-test--goto "[markdown]")
    (let ((parent (current-buffer))
          (expected "# %%\nx = 1\n\n# %% [markdown]\n# Hi\n# there\n\n# %%\ny = 2\n"))
      (+code-cells-edit-markdown-cell)
      (unwind-protect
          (progn
            (should (equal (buffer-string) ""))
            (insert "Hi")
            (edit-indirect-save)
            (insert "\nthere")
            (edit-indirect-commit)
            (with-current-buffer parent
              (should (equal (buffer-string) expected))))
        (when (bound-and-true-p edit-indirect--overlay)
          (edit-indirect-abort))))))

(ert-deftest helheim-code-cells-test-edit-rejects-code-cell ()
  (helheim-code-cells-test--with-notebook
    (helheim-code-cells-test--goto "y = x")
    (should-error (+code-cells-edit-markdown-cell) :type 'user-error)))

;;; Math spans

(defun helheim-code-cells-test--spans (text)
  "Return the math span strings `+code-cells-math-spans' finds in TEXT."
  (with-temp-buffer
    (insert text)
    (--map (apply #'buffer-substring-no-properties it)
           (+code-cells-math-spans (point-min) (point-max)))))

(ert-deftest helheim-code-cells-test-math-inline ()
  (should (equal (helheim-code-cells-test--spans "# a $x^2$ and $\\alpha$.")
                 '("$x^2$" "$\\alpha$"))))

(ert-deftest helheim-code-cells-test-math-delimiters ()
  (should (equal (helheim-code-cells-test--spans "\\(a\\) \\[b\\] $$c$$")
                 '("\\(a\\)" "\\[b\\]" "$$c$$"))))

(ert-deftest helheim-code-cells-test-math-display-multiline ()
  (should (equal (helheim-code-cells-test--spans "# $$\n# x = 1\n# $$\n# after")
                 '("$$\n# x = 1\n# $$"))))

(ert-deftest helheim-code-cells-test-math-not-math ()
  "Prices, escaped dollars, code spans and spaced dollars are not math."
  (should-not (helheim-code-cells-test--spans "# costs $5 and $10"))
  (should-not (helheim-code-cells-test--spans "# \\$x\\$"))
  (should-not (helheim-code-cells-test--spans "# run `echo $HOME$` now"))
  (should-not (helheim-code-cells-test--spans "# a $ b $ c"))
  (should-not (helheim-code-cells-test--spans "# empty $$ here")))

(ert-deftest helheim-code-cells-test-math-inline-stays-on-line ()
  (should-not (helheim-code-cells-test--spans "# $a\n# b$")))

(ert-deftest helheim-code-cells-test-math-unclosed-then-valid ()
  (should (equal (helheim-code-cells-test--spans "# $5 then \\(y\\)")
                 '("\\(y\\)"))))

(ert-deftest helheim-code-cells-test-math-entries-only-markdown ()
  "Only Markdown cells are scanned, and the LaTeX loses its comment prefixes."
  (with-temp-buffer
    (insert "x = '$a$'\n\n# %% [markdown]\n# $$\n# b\n# $$\n\n# %%\ny = '$c$'\n")
    (python-mode)
    (code-cells-mode)
    (should (equal (mapcar #'cl-third
                           (+code-cells--math-preview-entries (point-min) (point-max)))
                   '("$$\nb\n$$")))))

;;; Showing the formula source across renders

(defmacro helheim-code-cells-test--with-stub-render (&rest body)
  "Run BODY with Org's rendering replaced by synchronous placeholder overlays.
That is what Org does on a cache hit.  The number of formulas placed is
counted in `renders'."
  (declare (indent 0))
  `(progn
     (skip-unless (require 'org-latex-preview nil t))
     (let ((renders 0))
       (cl-letf (((symbol-function '+code-cells--latex-preamble) #'ignore)
                 ((symbol-function 'org-latex-preview-clear-overlays)
                  (lambda (&optional beg end)
                    (dolist (o (overlays-in (or beg (point-min)) (or end (point-max))))
                      (when (overlay-get o 'org-overlay-type)
                        (delete-overlay o)))))
                 ((symbol-function 'org-latex-preview-place)
                  (lambda (_type entries &rest _)
                    (pcase-dolist (`(,b ,e . ,_) entries)
                      (cl-incf renders)
                      (let ((ov (make-overlay b e)))
                        (overlay-put ov 'org-overlay-type 'org-latex-overlay)
                        (overlay-put ov 'org-preview-image "IMG")
                        (unless (overlay-get ov 'org-view-text)
                          (overlay-put ov 'display "IMG")))))))
         ,@body))))

(ert-deftest helheim-code-cells-test-math-source-survives-save ()
  "After a render on save, the formula at point shows its source, and
later commands do not render again."
  (helheim-code-cells-test--with-stub-render
    (helheim-code-cells-test--with-notebook
      (+code-cells-math-preview-mode)
      (helheim-code-cells-test--goto "\\alpha")
      (+code-cells--math-preview-post-command)
      (run-hooks 'after-save-hook)
      (setq renders 0)
      (dotimes (_ 3) (+code-cells--math-preview-post-command))
      (should (= renders 0))
      (should-not (overlay-get (+code-cells--math-overlay-at (point)) 'display))
      (goto-char (point-min))
      (+code-cells--math-preview-post-command)
      (should (= renders 0))
      (helheim-code-cells-test--goto "\\alpha")
      (should (overlay-get (+code-cells--math-overlay-at (point)) 'display)))))

(ert-deftest helheim-code-cells-test-math-preview-maybe ()
  "Org is not consulted without a Markdown cell, and previews go with the cells."
  (with-temp-buffer
    (insert "# %%\nx = 1\n")
    (python-mode)
    (code-cells-mode)
    (cl-letf (((symbol-function '+code-cells-math-preview-available-p)
               (lambda () (ert-fail "checked Org without a Markdown cell"))))
      (+code-cells-math-preview-maybe)))
  (helheim-code-cells-test--with-stub-render
    (helheim-code-cells-test--with-notebook
      (cl-letf (((symbol-function '+code-cells-math-preview-available-p)
                 (lambda () t)))
        (+code-cells-math-preview-maybe))
      (should +code-cells-math-preview-mode)
      (let ((code-cells-mode-hook '(+code-cells-math-preview-maybe)))
        (code-cells-mode -1))
      (should-not +code-cells-math-preview-mode))))

;;; Rendering (needs Org 10 and LaTeX)

(ert-deftest helheim-code-cells-test-math-render ()
  "Render a formula through Org and toggle it under point."
  (skip-unless (and (require 'org-latex-preview nil t)
                    (fboundp 'org-latex-preview-place)
                    (executable-find "latex")
                    (executable-find "dvisvgm")))
  (let ((org-latex-preview-process-default 'dvisvgm)
        (org-latex-preview-cache 'temp))
    (helheim-code-cells-test--with-notebook
      (+code-cells-preview-math)
      (let ((ov (+code-cells--math-overlay-at
                 (progn (helheim-code-cells-test--goto "$\\alpha$") (point)))))
        (should ov)
        (with-timeout (60 (ert-fail "LaTeX preview timed out"))
          (while (not (overlay-get ov 'org-preview-image))
            (accept-process-output nil 0.1)))
        (should (overlay-get ov 'display))
        ;; Point in the formula shows its source; leaving shows the image.
        (+code-cells--math-preview-post-command)
        (should-not (overlay-get ov 'display))
        (goto-char (point-min))
        (+code-cells--math-preview-post-command)
        (should (overlay-get ov 'display))))))

;;; helheim-code-cells-test.el ends here
