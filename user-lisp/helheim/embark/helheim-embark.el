;;; helheim-embark.el             -*- lexical-binding: t; no-byte-compile: t -*-
;;; Customization

(require 'hel)

(defgroup helheim-embark nil
  "Helheim's Embark configuration."
  :group 'helheim
  :prefix "helheim-embark-")

(defcustom helheim-embark-act-keys '("C-<m>" "M-'")
  "Global keys that open the Embark menu (`embark-act').
Each element is a key description as `keymap-global-set' takes it.

\"C-<m>\" is the key C-m told apart from RET.  Hel can do that on a
graphical frame and in a terminal that speaks the Kitty keyboard
protocol; in other terminals C-m is RET, so keep a key in the list that
every terminal can send, like \"M-\\='\".

The keys are global, so a key that Hel or a major mode binds does not
reach Embark there: \"M-o\", for example, moves up one element in Org
and Lisp buffers.

Set it with `setopt' or Customize: the old keys are then unbound and
the new ones bound."
  :type '(repeat key)
  :set (lambda (symbol keys)
         (when (boundp symbol)
           (dolist (key (symbol-value symbol))
             (when (eq (keymap-lookup global-map key) 'embark-act)
               (keymap-global-unset key t))))
         (set-default-toplevel-value symbol keys)
         (dolist (key keys)
           (keymap-global-set key 'embark-act)))
  :group 'helheim-embark)

;;; Keybindings

(hel-keymap-global-set
  "M-m"   'embark-dwim)

;; On QWERTY layout c, v, b keys are next to each other.
(hel-keymap-set minibuffer-local-map
  "C-c C-c" 'embark-export
  "C-c C-v" 'embark-collect
  "C-c C-b" 'embark-become)

;;; Config

(setup embark
  (:install t)
  ;; (:setopt which-key-use-C-h-commands nil)
  ;; (setq prefix-help-command 'embark-prefix-help-command)
  ;; Display Emabark menus with Which-key.
  (:setopt embark-indicators '(+embark-which-key-indicator
                               embark-highlight-indicator
                               embark-isearch-highlight-indicator))
  ;; Hide the modeline of the Embark live/completions buffers.
  (add-to-list 'display-buffer-alist
               '("\\`\\*Embark Collect \\(Live\\|Completions\\)\\*"
                 nil
                 (window-parameters (mode-line-format . none))))
  (:after-load
    (load "helheim-embark-lib" nil t)))

(setup embark-consult
  (:install t)
  (:after embark)
  (:require t))

;;; .
(provide 'helheim-embark)
;;; helheim-embark.el ends here
