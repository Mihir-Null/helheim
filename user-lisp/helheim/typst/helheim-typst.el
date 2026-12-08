;;; helheim-typst.el              -*- lexical-binding: t; no-byte-compile: t -*-
;;; Commentary:
;;
;; Typst documents: a tree-sitter major mode, an LSP server, compilation,
;; live preview and math rendered inside the buffer.
;;
;;   typst-ts-mode — highlighting, indentation, outline, imenu, structural
;;                   editing of headings, lists and grids; `typst compile'
;;                   and `typst watch' through compilation buffers.
;;   Tinymist      — the Typst language server: completion, diagnostics,
;;                   hover, go to definition, formatting (typstyle). Run
;;                   through Eglot (Helheim adds the server entry), or
;;                   lsp-mode (its own `lsp-typst' client), whichever
;;                   `helheim-lsp' finds loaded.
;;   typst-preview — live preview in a browser, served by Tinymist, with
;;                   jumps from source to preview and back.
;;   typst-overlay — equations compiled to SVG and drawn over their source;
;;                   the source comes back while point is inside.
;;
;; External programs: `typst', `tinymist', a C compiler for the grammar.
;;
;;; Code:
;;;; Major mode

(setup typst-ts-mode
  (:install t)
  (:when (treesit-available-p))
  ;; Pinned for tree-sitter libraries older than ABI 15, like the grammars
  ;; in `helheim-core'. The grammar has no tag past v0.11.0 (too old for
  ;; typst-ts-mode), so the pin is a commit, which only Emacs 31 honours.
  (:treesit typst
    "https://github.com/uben0/tree-sitter-typst"
    :commit (if (< (treesit-library-abi-version) 15)
                "46cf4ded12ee974a70bf8457263b67ad7ee0379d"))
  (:hook typst-ts-mode-hook (helheim-lsp +wrap-line-mode))
  ;; Fontify raw blocks (```lang ... ```) with the mode of their language,
  ;; as `helheim-markdown' does for code blocks.
  (:setopt typst-ts-enable-raw-blocks-highlight t))

;;;; LSP — Tinymist

(setup eglot
  (:after-load
    (+typst-register-tinymist)))

;;;; Live preview

(setup typst-preview
  (:install t)
  ;; Also find the Tinymist that `typst-ts-lsp-download-binary' fetched.
  (:after-load
    (:setopt typst-preview-executable (+typst-tinymist-program))))

;;;; Math rendered in the buffer

(setup typst-overlay
  (:install t)
  ;; Through a guard: without the `typst' program or the grammar the mode
  ;; signals an error, which would skip the rest of `typst-ts-mode-hook'
  ;; (Eglot, line wrapping).
  ;; `typst-overlay-use-flymake' keeps its default, `org': in Typst
  ;; buffers Tinymist already reports equation errors, and typst-overlay
  ;; would report them a second time.
  (:hook typst-ts-mode-hook +typst-overlay-maybe))

;;;; Auto-expanding snippets (curated, math-context-gated)

;; A port of the `helheim-latex' set, cut down to what Typst does not
;; already do natively. Left out on purpose:
;;   //            `a/b' is already a fraction, and `(a+b)/c' drops the parens
;;   (( [[ {{ ||   delimiters already scale to their content
;;   -> != >= <= ... |->   already shorthands in Typst math
(setup aas
  (:install t)
  (:hook typst-ts-mode-hook aas-activate-for-major-mode)
  (:after-load
    (aas-set-snippets 'typst-ts-mode
      :cond #'+typst-in-math-p
      "sr"    "^2"
      "cb"    "^3"
      ;; Not EE / AA: those name the Typst symbols 𝔼 and 𝔸.
      "EX"    "exists "
      "FA"    "forall "
      "notin" "in.not "

      ;; Automatic subscripts: x1 -> x_1, then 2 -> x_(12). The condition
      ;; also tells the expander whether to open, widen or extend.
      :cond #'+typst-auto-script-condition
      "0"  #'+typst-insert-script
      "1"  #'+typst-insert-script
      "2"  #'+typst-insert-script
      "3"  #'+typst-insert-script
      "4"  #'+typst-insert-script
      "5"  #'+typst-insert-script
      "6"  #'+typst-insert-script
      "7"  #'+typst-insert-script
      "8"  #'+typst-insert-script
      "9"  #'+typst-insert-script
      "ii" #'+typst-insert-script
      "jj" #'+typst-insert-script
      "nn" #'+typst-insert-script
      "kk" #'+typst-insert-script)))

;;;; Keys

;; Hel keys for `typst-ts-mode' come from Hel Collection
;; (modes/typst-ts-mode). Only the menu, defined here, is bound here.
(setup typst-ts-mode
  (:after-load
    (:keymap typst-ts-mode-map
      (:bind :state normal
        ", ?" '("menu" . helheim-typst-menu)))))

;;; .
(provide 'helheim-typst)
;;; helheim-typst.el ends here
