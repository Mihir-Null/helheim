;;; helheim-quarto.el              -*- lexical-binding: t; no-byte-compile: t -*-
;;; Commentary:
;;
;; Editing Quarto documents (.qmd) with quarto-mode, the Quarto project's own
;; Emacs package.  https://github.com/quarto-dev/quarto-emacs
;;
;; quarto-mode is a polymode: the prose is in `markdown-mode' and every code
;; chunk in the mode of its language (```{python} -> `python-mode', or
;; `python-ts-mode' through `major-mode-remap-alist').  Each chunk mode runs
;; in its own indirect buffer, which polymode swaps into the window as point
;; moves.  So in a chunk you get that language's indentation, completion and
;; keys.
;;
;;   - No language server starts in a chunk: it would see the whole .qmd as
;;     code.  The prose buffer still gets the Markdown server.
;;   - The YAML front matter is in `yaml-ts-mode' when its grammar is
;;     installed, else in `yaml-mode' when that is installed.
;;   - ", e" sends a chunk to the same place as ", e" in a "# %%" cell (see
;;     helheim-code-cells): a Jupyter kernel when the buffer is connected to
;;     one, otherwise the Python shell.
;;   - ", q p" runs `quarto preview' (quarto-mode's own command; it re-renders
;;     when you save), ", q r" renders through polymode's exporter.
;;
;; The `quarto' program must be on PATH.  hel-collection's polymode file
;; keeps the Hel state when point moves between chunks.
;;
;; Keys: ", ?" opens a menu of them.
;;
;;; Code:

(setup quarto-mode
  (:install t)
  ;; quarto-mode's autoloads put .qmd on `poly-quarto-mode'.
  (:hook poly-quarto-mode-hook +quarto-output-name-h)
  (:after-load
    (load "helheim-quarto-lib" nil t)
    (+quarto-exporter-fix-input)))

;; Polymode gives a chunk's indirect buffer the .qmd's file name, so the
;; chunk's mode hook would start a language server on the whole document.
(advice-add 'helheim-lsp :before-until #'+polymode-chunk-buffer-p)

(setup polymode-core
  (:after-load
    (add-hook 'polymode-init-inner-hook #'+polymode-chunk-eval-setup-h)))

(setup poly-markdown
  (:after-load
    (+poly-markdown-front-matter-mode-setup)))

;;;; Keys

(defvar-keymap helheim-quarto-map
  :prefix 'helheim-quarto-map
  "p"  '("preview" . quarto-preview)
  "s"  '("stop preview" . helheim-quarto-stop-preview)
  "r"  '("render" . polymode-export)
  "R"  '("render as ..." . polymode-set-exporter)
  "?"  '("menu" . helheim-quarto-menu))

(setup quarto-mode
  (:after-load
    (:keymap poly-quarto-mode-map
      (:bind :state normal
        ;; Chunks, like cells in helheim-code-cells.
        "] c"      '("next chunk" . polymode-next-chunk)
        "[ c"      '("previous chunk" . polymode-previous-chunk)
        "m c"      '("chunk" . polymode-mark-or-extend-chunk)
        "m i c"    '("chunk" . polymode-mark-or-extend-chunk)
        ;; <local-leader>
        ", e"      '("eval chunk" . polymode-eval-region-or-chunk)
        ", E"      '("eval buffer" . polymode-eval-buffer)
        ", a"      '("eval chunks above" . polymode-eval-buffer-from-beg-to-point)
        ", b"      '("eval chunk and below" . polymode-eval-buffer-from-point-to-end)
        ", t"      '("narrow to chunk" . polymode-toggle-chunk-narrowing)
        ", q"      '("quarto" . helheim-quarto-map)
        ", ?"      '("menu" . helheim-quarto-menu)))))

;;; .
(provide 'helheim-quarto)
;;; helheim-quarto.el ends here
