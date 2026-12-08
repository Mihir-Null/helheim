;;; helheim-code-cells-lib.el -*- lexical-binding: t -*-
;;; Commentary:
;;
;; Hel selection commands for `code-cells' cells, and editing of Jupytext
;; Markdown cells in a `markdown-mode' buffer.
;;
;; Cell bounds always come from `code-cells-command', the public entry point
;; of code-cells, so the cell grammar stays whatever
;; `code-cells-boundary-regexp' says it is.
;;
;;; Code:

(require 'cl-lib)
(require 'dash)
(require 'code-cells)
(require 'hel)
(require 'transient)

(declare-function edit-indirect-region "edit-indirect")
(declare-function markdown-mode "markdown-mode")
(defvar edit-indirect-guess-mode-function)

;;; Cell bounds

(defun +code-cells-bounds (&optional count no-header)
  "Return (BEG END) of the cell at point, or of COUNT cells from it.
With NO-HEADER non-nil, leave out the boundary line of the first cell."
  (funcall (code-cells-command #'list :no-header no-header)
           (or count 1)))

;;; Selection

(defun +code-cells--select (beg end)
  "Select BEG..END the Hel way, with point on the first line."
  (hel-set-region beg end -1))

;;;###autoload (autoload '+code-cells-mark-inner-cell "helheim-code-cells-lib" nil t)
(hel-define-command +code-cells-mark-inner-cell (count)
  "Select the body of the current cell, without its boundary line.
With COUNT, select that many cells starting from the current one."
  :multiple-cursors t
  :merge-selections t
  (interactive "p")
  (pcase-let ((`(,beg ,end) (+code-cells-bounds (max count 1) t)))
    (hel-push-point)
    ;; Like Hel's inner objects, leave out the blank lines after the code.
    (+code-cells--select beg (save-excursion
                               (goto-char end)
                               (skip-chars-backward " \t\n" beg)
                               (if (= (point) beg)
                                   end
                                 (min end (1+ (pos-eol))))))))

;;;###autoload (autoload '+code-cells-mark-a-cell "helheim-code-cells-lib" nil t)
(hel-define-command +code-cells-mark-a-cell (count)
  "Select the current cell including its boundary line.
With COUNT, select that many cells starting from the current one."
  :multiple-cursors t
  :merge-selections t
  (interactive "p")
  (hel-push-point)
  (apply #'+code-cells--select (+code-cells-bounds (max count 1))))

(defun +code-cells--neighbor (count)
  "Return a position in the cell COUNT cells away from the current one.
Negative COUNT looks backward.  Signal `user-error' at the buffer edges,
without moving point."
  (save-excursion
    (dotimes (_ (abs count))
      (pcase-let ((`(,beg ,end) (+code-cells-bounds)))
        (if (< count 0)
            (if (= beg (point-min))
                (user-error "No previous cell")
              (goto-char (1- beg)))
          (if (= end (point-max))
              (user-error "No next cell")
            (goto-char end)))))
    (point)))

(defun +code-cells--mark-neighbor (count)
  "Select the whole cell COUNT cells away from the current one."
  (let ((pos (+code-cells--neighbor count)))
    (hel-push-point)
    (goto-char pos)
    (apply #'+code-cells--select (+code-cells-bounds))))

;;;###autoload (autoload '+code-cells-mark-next-cell "helheim-code-cells-lib" nil t)
(hel-define-command +code-cells-mark-next-cell (count)
  "Select the next cell, or the COUNT-th next one."
  :multiple-cursors t
  :merge-selections t
  (interactive "p")
  (+code-cells--mark-neighbor count))

;;;###autoload (autoload '+code-cells-mark-previous-cell "helheim-code-cells-lib" nil t)
(hel-define-command +code-cells-mark-previous-cell (count)
  "Select the previous cell, or the COUNT-th previous one."
  :multiple-cursors t
  :merge-selections t
  (interactive "p")
  (+code-cells--mark-neighbor (- count)))

;;; Evaluation

;; Evaluating sends code to a REPL: once, not once for each cursor.
(dolist (command '(code-cells-eval code-cells-eval-and-step
                   code-cells-eval-above code-cells-eval-below
                   code-cells-eval-whole-buffer))
  (put command 'multiple-cursors nil))

;;;###autoload (autoload '+code-cells-eval "helheim-code-cells-lib" nil t)
(hel-define-command +code-cells-eval (count)
  "Evaluate the current cell, or COUNT cells from it.
Evaluate the selection instead when it covers whole lines, or was made
in Hel's extend mode.  In Hel nearly every motion selects something, so
a selection such as the word left by \"w\" does not count."
  :multiple-cursors nil
  (interactive "p")
  (if (and (use-region-p)
           (or hel--extend-selection (hel-linewise-selection-p)))
      (code-cells-eval (region-beginning) (region-end))
    (apply #'code-cells-eval (+code-cells-bounds count t))))

;;;###autoload (autoload '+code-cells-jupyter-eval "helheim-code-cells-lib" nil t)
(hel-define-command +code-cells-jupyter-eval ()
  "Evaluate the cell on \"C-c C-c\", otherwise the line or region.
Takes the place of `jupyter-eval-line-or-region', which Jupyter binds
to several keys, but only \"C-c C-c\" should evaluate the cell.  A
plain binding of \"C-c C-c\" would not do: Jupyter's minor mode map
comes first once Jupyter is loaded."
  :multiple-cursors nil
  (interactive)
  (if (equal (key-description (this-command-keys-vector)) "C-c C-c")
      (call-interactively #'+code-cells-eval)
    (call-interactively 'jupyter-eval-line-or-region)))

;;; Folding

;;;###autoload
(defun +code-cells-outline-maybe ()
  "Turn on `outline-minor-mode' along with `code-cells-mode'.
Cells are outline headings, so this makes them fold.  Meant for
`code-cells-mode-hook'; turning the cells off leaves outline alone, as
it may have been on before."
  (when code-cells-mode
    (outline-minor-mode)))

;;; Notebooks

;;;###autoload
(defun +code-cells-open-ipynb ()
  "Open a notebook as a script through Jupytext, or as JSON without it.
The program is looked up when the file is opened, so a PATH set up
after startup counts."
  (if (executable-find (car (cadr code-cells-convert-ipynb-style)))
      (code-cells-convert-ipynb)
    (message "Jupytext not found: showing the notebook as JSON")
    (js-json-mode)))

;;; Markdown cells

(defconst +code-cells-markdown-header-regexp
  (rx "[" (or "markdown" "md") "]")
  "Regexp that marks a cell boundary line as a Markdown cell.
Jupytext writes \"# %% [markdown]\" in the percent format.")

(defun +code-cells-markdown-cell-p ()
  "Return non-nil when point is inside a Markdown cell."
  (save-excursion
    (goto-char (car (+code-cells-bounds)))
    (and (looking-at code-cells-boundary-regexp)
         (re-search-forward +code-cells-markdown-header-regexp (pos-eol) t))))

(defun +code-cells-comment-prefix ()
  "Return the line comment prefix of the current buffer, without spaces.
Like `comment-region', repeat a one-character `comment-start' as
`comment-add' says, so Lisp modes get \";;\", as Jupytext writes."
  (string-trim (comment-padright (or comment-start "#") comment-add)))

(defun +code-cells-uncomment-markdown (text prefix)
  "Return TEXT with the comment PREFIX and one space removed from each line.
Lines that do not start with PREFIX are kept as they are."
  (replace-regexp-in-string (concat "^" (regexp-quote prefix) " ?")
                            "" text t t))

(defun +code-cells-comment-markdown (text prefix)
  "Return TEXT with each line commented out with PREFIX.
Empty lines become a bare PREFIX, the way Jupytext writes them, so
that `+code-cells-uncomment-markdown' reverses this exactly."
  (mapconcat (lambda (line)
               (if (string-empty-p line)
                   prefix
                 (concat prefix " " line)))
             (split-string text "\n")
             "\n"))

(defvar-local +code-cells--markdown-prefix nil
  "Comment prefix of the parent buffer of a Markdown edit buffer.")

(defun +code-cells--markdown-recomment (beg end)
  "Comment out the text a Markdown edit buffer just wrote at BEG.
Runs in the parent buffer from `edit-indirect-after-commit-functions',
on save as well as on commit, so the edit buffer itself always keeps
the plain Markdown.  END is where edit-indirect thinks the text ends."
  (when-let* ((ov (--first (and (= (overlay-start it) beg)
                                (overlay-get it 'edit-indirect-buffer))
                           (overlays-in beg (min (1+ end) (point-max)))))
              (buf (overlay-get ov 'edit-indirect-buffer))
              (prefix (and (buffer-live-p buf)
                           (buffer-local-value '+code-cells--markdown-prefix buf))))
    ;; Text written into an empty region (an empty cell) ends up before
    ;; BEG, END and the overlay, which all move past it: take its length
    ;; from the edit buffer.
    (let* ((size (with-current-buffer buf (buffer-size)))
           (was-empty (= beg end))
           (beg (if was-empty (- beg size) beg))
           (end (+ beg size))
           (text (buffer-substring-no-properties beg end)))
      (unless (and was-empty (string-empty-p text))
        (save-excursion
          (goto-char beg)
          (delete-region beg end)
          (insert (+code-cells-comment-markdown text prefix))
          (move-overlay ov beg (point))
          ;; Keep a blank line between the once empty cell and the next.
          (when (and was-empty (looking-at-p "\n."))
            (insert "\n")))))))

(defun +code-cells--markdown-edit-setup (prefix)
  "Turn the current edit-indirect buffer into plain Markdown.
PREFIX is the comment prefix of the parent buffer."
  (let ((text (buffer-string)))
    (erase-buffer)
    (insert (+code-cells-uncomment-markdown text prefix)))
  (set-buffer-modified-p nil)
  (if (fboundp 'markdown-mode) (markdown-mode) (text-mode))
  (setq-local +code-cells--markdown-prefix prefix))

;;;###autoload (autoload '+code-cells-edit-markdown-cell "helheim-code-cells-lib" nil t)
(hel-define-command +code-cells-edit-markdown-cell ()
  "Edit the Markdown cell at point as Markdown, in a separate buffer.
The comment prefixes are stripped for editing and put back on commit
\(\\[edit-indirect-commit]); \\[edit-indirect-abort] drops the edit."
  :multiple-cursors nil
  (interactive)
  (require 'edit-indirect)
  (unless (+code-cells-markdown-cell-p)
    (user-error "Not in a Markdown cell"))
  (pcase-let* ((`(,beg ,end) (+code-cells-bounds 1 t))
               ;; Keep the blank lines that separate cells out of the edit,
               ;; so that committing never touches them.
               (end (save-excursion
                      (goto-char end)
                      (skip-chars-backward " \t\n" beg)
                      (point)))
               (prefix (+code-cells-comment-prefix))
               (edit-indirect-guess-mode-function
                (lambda (&rest _)
                  (+code-cells--markdown-edit-setup prefix))))
    (add-hook 'edit-indirect-after-commit-functions
              #'+code-cells--markdown-recomment nil t)
    (edit-indirect-region beg end t)))

;;; Math preview in Markdown cells

;; Rendering goes through Org's LaTeX preview (Org 10, `org-latex-preview'),
;; so the LaTeX process, cache and appearance are the ones configured for Org.
;; Org's own `org-latex-preview-mode' cannot be reused for the auto toggle: it
;; finds fragments with the Org parser.  The toggle below does the same job for
;; the spans found by `+code-cells-math-spans'.

(declare-function org-latex-preview-place "org-latex-preview")
(declare-function org-latex-preview-clear-overlays "org-latex-preview")
(declare-function org-latex-preview--get-preamble "org-latex-preview")
(defvar org-latex-preview-process-default)
(defvar org-latex-preview-process-alist)
(defvar +code-cells-math-preview-mode)

(defconst +code-cells--math-delimiters
  '(("$$" . "$$") ("$" . "$") ("\\[" . "\\]") ("\\(" . "\\)"))
  "Opening and closing math delimiters, longest opening first.")

(defun +code-cells--escaped-p (pos)
  "Return non-nil when the character at POS is escaped by a backslash."
  (save-excursion
    (goto-char pos)
    (cl-oddp (- (point) (progn (skip-chars-backward "\\\\") (point))))))

(defun +code-cells--math-close (open close limit)
  "Return the end of the math span opened by OPEN, or nil.
Point is just after OPEN.  CLOSE is the closing delimiter.  Search no
further than LIMIT.  Inline \"$\" math follows Pandoc's rule: no space
after the opening \"$\", none before the closing one, no digit after
it, and it stays on one line."
  (let ((inline (equal open "$"))
        (content-beg (point))
        found)
    (when (or (not inline)
              (not (memq (char-after) '(?\s ?\t ?\n nil))))
      (while (and (not found)
                  (search-forward close (if inline (min limit (pos-eol)) limit) t))
        (let ((close-beg (match-beginning 0)))
          (cond
           ((+code-cells--escaped-p close-beg))
           ((= close-beg content-beg))  ; empty: "$$" read as "$" "$"
           ((and inline (memq (char-before close-beg) '(?\s ?\t))))
           ((and inline (memq (char-after) '(?0 ?1 ?2 ?3 ?4 ?5 ?6 ?7 ?8 ?9))))
           (t (setq found (point)))))))
    found))

(defun +code-cells-math-spans (beg end)
  "Return a list of (START END) for each math span between BEG and END.
Recognised: $...$, $$...$$, \\(...\\) and \\[...\\].  Escaped
delimiters and `code spans' are skipped.  Display math may span lines."
  (save-excursion
    (goto-char beg)
    (let ((open-re (rx (or "`" "$$" "$" "\\[" "\\(")))
          spans)
      (while (re-search-forward open-re end t)
        (let ((start (match-beginning 0))
              (open (match-string 0)))
          (cond
           ((+code-cells--escaped-p start))
           ((equal open "`")
            ;; A code span ends at the next backtick on the same line.
            (search-forward "`" (min end (pos-eol)) 'move))
           (t
            (let ((stop (+code-cells--math-close
                         open (cdr (assoc open +code-cells--math-delimiters))
                         end)))
              (if stop
                  (progn (push (list start stop) spans)
                         (goto-char stop))
                ;; Not math: resume right after this delimiter.
                (goto-char (+ start (length open)))))))))
      (nreverse spans))))

(defun +code-cells--markdown-cells (&optional beg end)
  "Return (BEG END) of the body of every Markdown cell in the buffer.
With BEG and END, only of the cells from the one at BEG to END."
  (save-excursion
    (goto-char (or beg (point-min)))
    (let ((limit (or end (point-max)))
          cells)
      (while (and (not (eobp)) (< (point) limit))
        (pcase-let ((`(,cell-beg ,cell-end) (+code-cells-bounds)))
          (goto-char cell-beg)
          (when (and (looking-at code-cells-boundary-regexp)
                     (re-search-forward +code-cells-markdown-header-regexp
                                        (pos-eol) t))
            (forward-line)
            (push (list (point) cell-end) cells))
          (goto-char (max cell-end (1+ (point))))))
      (nreverse cells))))

(defvar-local +code-cells--latex-preamble nil
  "LaTeX preamble for previews, built from an empty Org buffer.
Org builds it from the Org buffer settings, which a source buffer has
none of, so the global Org settings are what counts.  Like Org's own
cache, it is built again when the previews are turned on, so that
changed settings take effect.")

(defun +code-cells--latex-preamble ()
  "Return the LaTeX preamble used for math previews."
  (or +code-cells--latex-preamble
      (setq +code-cells--latex-preamble
            (with-temp-buffer
              (delay-mode-hooks (org-mode))
              (org-latex-preview--get-preamble)))))

(defun +code-cells-math-preview-available-p ()
  "Return non-nil if this Emacs and system can render math previews."
  (and (display-graphic-p)
       (require 'org-latex-preview nil t)
       (fboundp 'org-latex-preview-place)
       (-all? #'executable-find
              (plist-get (alist-get org-latex-preview-process-default
                                    org-latex-preview-process-alist)
                         :programs))))

(defun +code-cells--math-preview-entries (beg end)
  "Return `org-latex-preview-place' entries for Markdown math in BEG..END."
  (let ((prefix (+code-cells-comment-prefix)))
    (cl-loop for (cell-beg cell-end) in (+code-cells--markdown-cells beg end)
             when (and (< cell-beg end) (> cell-end beg))
             nconc (cl-loop for (s e) in (+code-cells-math-spans cell-beg cell-end)
                            collect (list s e (+code-cells-uncomment-markdown
                                               (buffer-substring-no-properties s e)
                                               prefix))))))

;;;###autoload (autoload '+code-cells-preview-math "helheim-code-cells-lib" nil t)
(hel-define-command +code-cells-preview-math (&optional beg end)
  "Render the math in Markdown cells between BEG and END.
Interactively, or with no arguments, the whole buffer."
  :multiple-cursors nil
  (interactive)
  (unless (and (require 'org-latex-preview nil t)
               (fboundp 'org-latex-preview-place))
    (user-error "Math preview needs Org 10 (`org-latex-preview')"))
  (let ((beg (or beg (point-min)))
        (end (or end (point-max))))
    (org-latex-preview-clear-overlays beg end)
    (when-let* ((entries (+code-cells--math-preview-entries beg end)))
      (org-latex-preview-place org-latex-preview-process-default entries
                               nil (+code-cells--latex-preamble)))
    (when +code-cells-math-preview-mode
      (+code-cells--math-preview-reopen))))

;;;###autoload (autoload '+code-cells-clear-math-preview "helheim-code-cells-lib" nil t)
(hel-define-command +code-cells-clear-math-preview ()
  "Remove all math previews from the buffer."
  :multiple-cursors nil
  (interactive)
  (when (fboundp 'org-latex-preview-clear-overlays)
    (org-latex-preview-clear-overlays)))

;;;; Showing the source under point

(defvar-local +code-cells--open-math-overlay nil
  "Preview overlay whose LaTeX source is shown because point is in it.")

(defun +code-cells--math-overlay-at (pos)
  "Return the math preview overlay at POS, if any."
  (--first (eq (overlay-get it 'org-overlay-type) 'org-latex-overlay)
           (overlays-at pos)))

(defun +code-cells--open-math-overlay (ov)
  "Hide the image of OV, showing its LaTeX source."
  (overlay-put ov 'display nil)
  (overlay-put ov 'org-view-text t)
  (when-let* ((face (overlay-get ov 'face)))
    (overlay-put ov 'org-hidden-face face)
    (overlay-put ov 'face nil))
  (setq +code-cells--open-math-overlay ov))

(defun +code-cells--close-math-overlay (ov)
  "Show the image of OV again, rendering it anew if its text changed."
  (setq +code-cells--open-math-overlay nil)
  (if (eq (overlay-get ov 'org-preview-state) 'modified)
      ;; Re-scan the whole cell: an edit may have split, joined or removed
      ;; spans.  Unchanged formulas come back from Org's cache.
      (pcase-let ((`(,beg ,end)
                   (save-excursion
                     (goto-char (overlay-start ov))
                     (+code-cells-bounds))))
        (+code-cells-preview-math beg end))
    (overlay-put ov 'org-view-text nil)
    (when-let* ((face (overlay-get ov 'org-hidden-face)))
      (overlay-put ov 'face face)
      (overlay-put ov 'org-hidden-face nil))
    (overlay-put ov 'display (overlay-get ov 'org-preview-image))))

(defun +code-cells--math-preview-reopen ()
  "Show the source of the formula at point again after a render.
A render deletes the overlays it covers, the open one included, and
puts new ones in their place."
  (let ((open +code-cells--open-math-overlay))
    (when (and open (not (overlay-buffer open)))
      (setq +code-cells--open-math-overlay nil)))
  (unless +code-cells--open-math-overlay
    (when-let* ((here (+code-cells--math-overlay-at (point))))
      (+code-cells--open-math-overlay here))))

(defun +code-cells--math-preview-post-command ()
  "Show the LaTeX source of the formula at point, and images elsewhere."
  (let ((open +code-cells--open-math-overlay))
    ;; An overlay deleted by a render, or with its text, needs no closing.
    (when (and open (not (overlay-buffer open)))
      (setq open nil
            +code-cells--open-math-overlay nil))
    (unless (eq open (+code-cells--math-overlay-at (point)))
      (when open (+code-cells--close-math-overlay open))
      ;; Look again: closing may have rendered the cell anew.
      (+code-cells--math-preview-reopen))))

;;;###autoload
(define-minor-mode +code-cells-math-preview-mode
  "Show the math in Markdown cells as images.
The formula at point shows its LaTeX source instead.  After an edit,
it is rendered again when point leaves it, and new formulas are
rendered on save.  Rendering uses Org's LaTeX preview settings."
  :lighter nil
  (if +code-cells-math-preview-mode
      (progn
        (setq +code-cells--latex-preamble nil)
        (add-hook 'post-command-hook #'+code-cells--math-preview-post-command nil t)
        (add-hook 'after-save-hook #'+code-cells-preview-math nil t)
        (+code-cells-preview-math))
    (remove-hook 'post-command-hook #'+code-cells--math-preview-post-command t)
    (remove-hook 'after-save-hook #'+code-cells-preview-math t)
    (setq +code-cells--open-math-overlay nil)
    (+code-cells-clear-math-preview)))

;; Rendering is per buffer: once is enough with multiple cursors.
(put '+code-cells-math-preview-mode 'multiple-cursors nil)

;;;###autoload
(defun +code-cells-math-preview-maybe ()
  "Turn on `+code-cells-math-preview-mode' where previews can be rendered.
That is, in a graphical frame, with Org 10 and the programs of
`org-latex-preview-process-default' installed, when the buffer has a
Markdown cell.  Meant for `code-cells-mode-hook': it also turns the
previews off with the cells.  Org is loaded only for a buffer with a
Markdown cell."
  (cond
   ((not code-cells-mode)
    (when +code-cells-math-preview-mode
      (+code-cells-math-preview-mode -1)))
   ((and (+code-cells--markdown-cells)
         (+code-cells-math-preview-available-p))
    (+code-cells-math-preview-mode))))

;;; Menu

(defun +code-cells-jupyter-available-p ()
  "Non-nil when helheim-jupyter is loaded, for the Kernel group of the menu."
  (featurep 'helheim-jupyter))

;; The keys repeat the local-leader keys (", e", ", n", ...) of
;; `code-cells-mode-map', so the menu also teaches them.  "]" and "["
;; keep the menu open, to step through cells.
;;;###autoload (autoload 'helheim-code-cells-menu "helheim-code-cells-lib" nil t)
(transient-define-prefix helheim-code-cells-menu ()
  "Menu of cell commands: move, evaluate, edit and the Jupyter kernel."
  [["Move"
    ("]" "next cell" +code-cells-mark-next-cell :transient t)
    ("[" "previous cell" +code-cells-mark-previous-cell :transient t)
    ("<up>" "move cell up" code-cells-move-cell-up :transient t)
    ("<down>" "move cell down" code-cells-move-cell-down :transient t)]
   ["Evaluate"
    ("e" "cell" +code-cells-eval)
    ("n" "cell and step" code-cells-eval-and-step)
    ("a" "cells above" code-cells-eval-above)
    ("b" "cell and below" code-cells-eval-below)
    ("E" "buffer" code-cells-eval-whole-buffer)]
   ["Edit"
    ("d" "duplicate cell" code-cells-duplicate)
    (";" "comment cell" code-cells-comment-or-uncomment)
    ("'" "edit markdown cell" +code-cells-edit-markdown-cell)
    ("p" "preview math" +code-cells-preview-math)
    ("P" "math preview mode" +code-cells-math-preview-mode)]
   ["Kernel"
    :if +code-cells-jupyter-available-p
    ("j" "start kernel" jupyter-run-repl)
    ("J" "attach kernel" jupyter-repl-associate-buffer)
    ("k" "Jupyter menu" helheim-jupyter-menu)]])

;;; .
(provide 'helheim-code-cells-lib)
;;; helheim-code-cells-lib.el ends here
