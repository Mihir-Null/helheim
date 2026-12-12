;;; helheim-org-babel.el          -*- lexical-binding: t; no-byte-compile: t -*-
;;; Commentary:
;;
;; Org Babel for literate programming: noweb references, tangling on
;; save, one session per file for the REPL languages, caching, and
;; evaluation that does not block Emacs.
;;
;;   noweb    <<name>> lines are expanded when a block is executed or
;;            tangled; exports show the reference
;;            (`helheim-org-babel-noweb', default "no-export").
;;   tangle   saving an Org file with a `:tangle' target writes the
;;            tangled files (`helheim-org-babel-tangle-on-save').  Blocks
;;            are tangled with link comments, so `SPC n o' in the tangled
;;            file jumps back to the block and `SPC n O' detangles.
;;   async    Python, R and shell blocks run in a session per file with
;;            Org's own `:async yes'; Jupyter blocks too.  Other blocks
;;            run in a background Emacs through ob-async
;;            (`helheim-org-babel-async'); Emacs Lisp stays here.
;;   cache    blocks without a session default to `:cache yes'
;;            (`helheim-org-babel-cache').
;;   ob-LANG  the Babel library of a language is loaded the first time a
;;            block of it is used: no `org-babel-load-languages' to keep.
;;
;; Org still asks before running each block (`org-confirm-babel-evaluate').
;;
;; Keys, in Org buffers: ", b" (also "SPC SPC b"), ", b ?" for a menu.
;; The full Org Babel map stays on "C-c C-v" ("SPC c v").
;;
;; Options: M-x customize-group RET helheim-org-babel.  They are defined in
;; helheim-org-babel-lib.el.
;;
;;; Code:

;;;; Header argument defaults

(setup ob-core
  (:after-load
    (+org-babel-set-default-header-args)
    (dolist (lang helheim-org-babel-session-languages)
      (+org-babel-set-session-defaults lang))
    ;; Load the library of a block's language the first time it is used.
    (advice-add 'org-babel-get-src-block-info :filter-return
                #'+org-babel-load-language-a)))

(setup ob-tangle
  (:after-load
    ;; Tangling needs each language's file extension, which its library
    ;; defines.
    (add-hook 'org-babel-pre-tangle-hook #'+org-babel-load-buffer-languages-h)))

(with-eval-after-load 'ob-jupyter
  (advice-add 'org-babel-jupyter-make-language-alias :after
              #'+org-babel-jupyter-defaults-a))

;;;; Tangle on save

(setup org
  (:hook org-mode-hook +org-babel-tangle-on-save-setup-h))

;;;; Async evaluation of blocks without a session

;; ob-async runs a block in a second Emacs (async.el) and puts the result
;; in place when it finishes.  Its advice takes every block that has an
;; `:async' argument; `+org-babel-ob-async-a', added after it and so run
;; first, chooses which blocks go there (`helheim-org-babel-async').
(setup ob-async
  (:install t)
  (:after ob-core)
  (:require t)
  (:after-load
    ;; Depth -50: outside ob-async's advice, whichever is added first.
    (advice-add 'org-babel-execute-src-block :around #'+org-babel-ob-async-a
                '((depth . -50)))))

;;;; Keys

(defvar-keymap helheim-org-babel-map
  :prefix 'helheim-org-babel-map
  "e"  '("execute block" . org-babel-execute-src-block)
  "s"  '("execute subtree" . org-babel-execute-subtree)
  "E"  '("execute buffer" . org-babel-execute-buffer)
  "k"  '("remove result" . org-babel-remove-result-one-or-many)
  "t"  '("tangle file" . org-babel-tangle)
  "T"  '("tangle block" . helheim-org-babel-tangle-block)
  "d"  '("detangle file" . helheim-org-babel-detangle)
  "v"  '("expanded block (noweb)" . org-babel-expand-src-block)
  "i"  '("block info" . org-babel-view-src-block-info)
  "j"  '("jump to named block" . org-babel-goto-named-src-block)
  "n"  '("next block" . org-babel-next-src-block)
  "p"  '("previous block" . org-babel-previous-src-block)
  "z"  '("switch to session" . org-babel-switch-to-session)
  "?"  '("menu" . helheim-org-babel-menu))

;; ", b" sits next to helheim-org-keys' "," keys: bind it once those are.
(with-eval-after-load 'helheim-org-keys
  (setup org-keys
    (:after-load
      (:keymap org-mode-map
        (:bind :state normal
          ", b"  '("babel" . helheim-org-babel-map))))))

;; In a tangled file: back to the Org block, or copy edits back into it.
(setup org-keys
  (:global-bind
    "C-c n o"  '("org block of tangled code" . helheim-org-babel-jump-to-org)
    "C-c n O"  '("detangle this file" . helheim-org-babel-detangle)))

;;; .
(provide 'helheim-org-babel)
;;; helheim-org-babel.el ends here
