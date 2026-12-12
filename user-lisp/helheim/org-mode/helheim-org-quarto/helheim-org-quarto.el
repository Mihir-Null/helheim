;;; helheim-org-quarto.el         -*- lexical-binding: t; no-byte-compile: t -*-
;;; Commentary:
;;
;; Export of Org documents to Quarto Markdown (.qmd) with ox-quarto, and
;; Quarto preview and render from Org.  https://quarto.org
;;
;; Every source block becomes a Quarto code cell, which `quarto render'
;; and `quarto preview' run.  So by default:
;;
;;   - Org runs no block when exporting to Quarto: Quarto is the one that
;;     evaluates (`helheim-org-quarto-org-evaluates').
;;   - <<name>> references are expanded in the cells, also with
;;     `:noweb no-export' (`helheim-org-quarto-expand-noweb').
;;   - `jupyter-python' blocks become `python' cells
;;     (`helheim-org-quarto-languages').
;;   - The front matter caches cell results: `execute: cache: true'
;;     (`helheim-org-quarto-frontmatter-defaults').
;;   - While `quarto preview' of a file runs, saving the Org file writes
;;     the .qmd again and the preview updates
;;     (`helheim-org-quarto-export-on-save').  Org runs no code for that.
;;
;; Quarto runs in a compilation buffer, so Emacs is not blocked while it
;; renders.  The `quarto' program must be on PATH.
;;
;; Keys, in Org buffers: ", q" (also "SPC SPC q"), ", q ?" for a menu.
;; The export dispatcher (", e") has it under "Q".
;;
;; Options: M-x customize-group RET helheim-org-quarto.  They are defined
;; in helheim-org-quarto-lib.el; ox-quarto's own are in the
;; `org-export-quarto' group.
;;
;;; Code:

;; ox-quarto is not on MELPA.
(setup ox-quarto
  (:install ox-quarto :host github :repo "jrgant/ox-quarto")
  (:after ox)
  (:require t))

(setup ox
  (:after-load
    (add-hook 'org-export-filter-src-block-functions
              #'+org-quarto-src-block-filter)
    (add-hook 'org-export-filter-final-output-functions
              #'+org-quarto-final-output-filter)))

(setup ob-core
  (:after-load
    (advice-add 'org-babel-noweb-p :around #'+org-quarto-noweb-p-a)))

(setup ob-exp
  (:after-load
    (advice-add 'org-babel-exp-results :around #'+org-quarto-exp-results-a)))

;;;; Export on save while previewing

(setup org
  (:hook org-mode-hook +org-quarto-export-on-save-setup-h))

;;;; Keys

(defvar-keymap helheim-org-quarto-map
  :prefix 'helheim-org-quarto-map
  "p"  '("preview" . helheim-org-quarto-preview)
  "h"  '("preview as HTML" . helheim-org-quarto-preview-html)
  "s"  '("stop preview" . helheim-org-quarto-stop-preview)
  "r"  '("render" . helheim-org-quarto-render)
  "f"  '("export to .qmd" . helheim-org-quarto-export)
  "b"  '("export to buffer" . helheim-org-quarto-export-buffer)
  "i"  '("insert header" . helheim-org-quarto-insert-header)
  "?"  '("menu" . helheim-org-quarto-menu))

;; ", q" sits next to helheim-org-keys' "," keys: bind it once those are.
(with-eval-after-load 'helheim-org-keys
  (setup org-keys
    (:after-load
      (:keymap org-mode-map
        (:bind :state normal
          ", q"  '("quarto" . helheim-org-quarto-map))))))

;;; .
(provide 'helheim-org-quarto)
;;; helheim-org-quarto.el ends here
