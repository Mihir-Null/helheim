;;; helheim-vterm.el              -*- lexical-binding: t; no-byte-compile: t -*-

;; vterm is loaded by its first use, not at startup: loading it compiles
;; its native module when that is missing.

(setup vterm
  (:when (bound-and-true-p module-file-suffix)) ; requires dynamic-modules support
  (:install t)
  (:setopt vterm-max-scrollback 5000) ; instead of 1000
  (:global-bind
    "C-c o T" '("vterm" . vterm))
  ;; "C-c o t" is the terminal key.  helheim-ghostel claims it when it is
  ;; loaded, before or after this module; otherwise it opens vterm.
  (unless (keymap-lookup mode-specific-map "o t")
    (:global-bind
      "C-c o t" '("vterm" . vterm))))

(setup project
  (:when (bound-and-true-p module-file-suffix))
  (:after-load
    (add-to-list 'project-kill-buffer-conditions '(derived-mode . vterm-mode))))

(setup hel-vterm
  (:when (bound-and-true-p module-file-suffix))
  (:install hel-vterm :host github :repo "helheim-emacs/hel-vterm")
  (:after vterm)
  (:require t))

;;; .
(provide 'helheim-vterm)
;;; helheim-vterm.el ends here
