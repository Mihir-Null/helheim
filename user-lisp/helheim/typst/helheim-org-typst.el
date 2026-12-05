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
;;                   Emacs 30.1 or later only.
;;
;;; Code:

(require 'helheim-typst) ;; the Typst grammar and `typst-ts-mode'

;; Runs now if `helheim-latex' is already loaded, or later when it is.
(with-eval-after-load 'helheim-latex
  (display-warning
   'helheim
   "`helheim-org-typst' and `helheim-latex' both render `$..$' in Org
buffers. Require only one of them."
   :warning))

;;;; Rendered math

(defun helheim-org-typst-enable ()
  "Turn on `typst-overlay-mode' in this Org buffer if it can start.
Without the `typst' program or the Typst grammar (built the first time
a Typst file is opened) the mode signals an error, which would stop the
rest of `org-mode-hook'; skip it and say what is missing.

Flymake, which lists the equations that fail to compile, is turned on
only when the buffer holds a `$', so agenda files and plain notes stay
without it."
  (when (and (+typst-overlay-maybe)
             (save-excursion
               (goto-char (point-min))
               (search-forward "$" nil t)))
    (flymake-mode 1)))

(setup typst-overlay
  (:hook org-mode-hook helheim-org-typst-enable))

;;;; Typst source blocks

;; `C-c '' on a Typst block, or on an export block, opens it in
;; `typst-ts-mode' (Org would otherwise look for `typst-mode'), and Typst
;; src blocks are fontified by it.
(setup org-src
  (:after-load
    (add-to-list 'org-src-lang-modes '("typst" . typst-ts))))

;;;; Export

;; ox-typst requires Emacs 30.1 and Org 9.7.
(setup ox-typst
  (:install t)
  (:when (version<= "30.1" emacs-version))
  (:after ox)
  (:require t))

;;; .
(provide 'helheim-org-typst)
;;; helheim-org-typst.el ends here
