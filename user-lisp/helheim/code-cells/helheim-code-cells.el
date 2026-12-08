;;; helheim-code-cells.el          -*- lexical-binding: t; no-byte-compile: t -*-
;;; Commentary:
;;
;; Notebook-style editing of ordinary source files with `code-cells'.
;;
;; A cell starts at a "# %%" comment line (the Jupytext "percent" format,
;; also used by VS Code, Spyder and PyCharm).  `code-cells-mode' turns on by
;; itself in any `prog-mode' buffer whose first 5000 characters contain such a
;; line.  Cells are outline headings, and `outline-minor-mode' comes on with
;; the mode, so folding and the outline keys work on them.
;;
;; Cells are evaluated by the first match in `code-cells-eval-region-commands':
;; a Jupyter kernel when `jupyter-repl-interaction-mode' is on (see
;; `helheim-jupyter'), otherwise the built-in Python shell.
;;
;; With the `jupytext' program on PATH, .ipynb files open as percent-format
;; scripts and are written back as notebooks on save; without it, as JSON.
;;
;;; Code:

(setup code-cells
  (:install t)
  (:hook prog-mode-hook code-cells-mode-maybe)
  ;; The major mode of a converted notebook already turns the mode on through
  ;; `prog-mode-hook'.  Upstream's default would turn it on a second time,
  ;; which makes `outline-level' call itself forever.
  (:setopt code-cells-convert-ipynb-hook nil)
  (:hook code-cells-mode-hook +code-cells-outline-maybe)
  ;; code-cells' autoloads open notebooks through Jupytext unconditionally,
  ;; which fails without it.  Take over that entry: through Jupytext when it
  ;; is on PATH, otherwise as JSON.  Loading code-cells.el adds its entry
  ;; again, in front, when the autoloads have not, so drop it then.
  (add-to-list 'auto-mode-alist '("\\.ipynb\\'" . +code-cells-open-ipynb))
  (:after-load
    (setq auto-mode-alist
          (rassq-delete-all 'code-cells-convert-ipynb auto-mode-alist))))

;; Markdown cells are edited through edit-indirect (see
;; `+code-cells-edit-markdown-cell'), which helheim-core installs.

;; Math in Markdown cells is rendered through Org's LaTeX preview, with the
;; same process and cache as Org notes.  On by default where it can work: a
;; graphical frame, Org 10, and the LaTeX programs on PATH.
(setup code-cells
  (:hook code-cells-mode-hook +code-cells-math-preview-maybe))

;;;; Keys

(setup code-cells
  (:after-load
    (:keymap code-cells-mode-map
      (:bind :state normal
        ;; Selection, following Hel's "] f" / "m i f" for functions.
        "] c"      '("next cell" . +code-cells-mark-next-cell)
        "[ c"      '("previous cell" . +code-cells-mark-previous-cell)
        "m c"      '("inner cell" . +code-cells-mark-inner-cell)
        "m i c"    '("inner cell" . +code-cells-mark-inner-cell)
        "m a c"    '("a cell" . +code-cells-mark-a-cell)
        ;; Same keys as moving Markdown subtrees.
        "M-<up>"   'code-cells-move-cell-up
        "M-<down>" 'code-cells-move-cell-down
        ;; <local-leader>
        ", e"      '("eval cell" . +code-cells-eval)
        ", n"      '("eval cell and step" . code-cells-eval-and-step)
        ", a"      '("eval cells above" . code-cells-eval-above)
        ", b"      '("eval cell and below" . code-cells-eval-below)
        ", E"      '("eval buffer" . code-cells-eval-whole-buffer)
        ", d"      '("duplicate cell" . code-cells-duplicate)
        ", ;"      '("comment cell" . code-cells-comment-or-uncomment)
        ;; Like ", '" in Org: edit the element at point in its own mode.
        ", '"      '("edit markdown cell" . +code-cells-edit-markdown-cell)
        ", p"      '("preview math" . +code-cells-preview-math)
        ", ?"      '("menu" . helheim-code-cells-menu))
      (:bind
        "C-c t l"  '("math preview" . +code-cells-math-preview-mode)
        ;; jupyter-repl-interaction-mode puts eval line/region on "C-c C-c";
        ;; in a cell buffer the cell is the more useful unit.  Its other keys
        ;; for that command ("C-x C-e", "C-c j e") keep the line or region.
        "<remap> <jupyter-eval-line-or-region>" '+code-cells-jupyter-eval))))

;;; .
(provide 'helheim-code-cells)
;;; helheim-code-cells.el ends here
