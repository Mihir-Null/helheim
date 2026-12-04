;;; helheim-org-typst.el           -*- lexical-binding: t; no-byte-compile: t -*-
;;; Commentary:
;;
;; Typst math in Org notes, and export of Org documents to Typst.
;;
;; Opt-in, and an alternative to the Org half of `helheim-latex': both
;; claim `$..$' in Org buffers, so require one or the other.
;;
;;   typst-overlay — renders `$..$' in Org as Typst math: `$x$' is
;;                   inline, `$ x $' is display. Definitions (`#let',
;;                   `#import') go in `#+begin_export typst' blocks.
;;   ox-typst      — Org export back-end, under `y' in `org-export-dispatch'.
;;
;;; Code:

(require 'helheim-typst) ;; the Typst grammar and `typst-ts-mode'

(when (featurep 'helheim-latex)
  (display-warning
   'helheim
   "`helheim-org-typst' and `helheim-latex' both render `$..$' in Org
buffers. Require only one of them."
   :warning))

;;;; Rendered math

(defun helheim-org-typst-enable ()
  "Turn on `typst-overlay-mode' in this Org buffer once the grammar exists.
The Typst grammar is built the first time a Typst file is opened.
Until then `typst-overlay-mode' refuses to start with an error, which
would stop the rest of `org-mode-hook'; skip it and say how to get it."
  (if (treesit-language-available-p 'typst)
      (typst-overlay-mode 1)
    (message "Typst math in Org is off until the Typst grammar is built: \
open a .typ file, or M-x treesit-install-language-grammar RET typst")))

(setup typst-overlay
  (:hook org-mode-hook (helheim-org-typst-enable flymake-mode)))

;;;; Typst source blocks

;; `C-c '' on a Typst block, or on an export block, opens it in
;; `typst-ts-mode' (Org would otherwise look for `typst-mode'), and Typst
;; src blocks are fontified by it.
(setup org-src
  (:after-load
    (add-to-list 'org-src-lang-modes '("typst" . typst-ts))))

;;;; Export

(setup ox-typst
  (:install t)
  (:after ox)
  (:require t))

;;; .
(provide 'helheim-org-typst)
;;; helheim-org-typst.el ends here
