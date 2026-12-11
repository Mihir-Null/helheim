;;; helheim-snippets.el -*- lexical-binding: t; no-byte-compile: t -*-

;;; Options

(defgroup helheim-snippets nil
  "Snippets with YASnippet."
  :group 'helheim
  :prefix "helheim-snippets-")

(defcustom helheim-snippets-trigger ?/
  "Character that opens the completion menu with the snippets, or nil.
Type it where a word can start (at the beginning of a line, after a
space or a tab) to see every snippet of the current mode; go on typing
to narrow the list by snippet key.  The character is removed when a
snippet is chosen.

Nil means no trigger character: use \\[yas-insert-snippet], or set
`helheim-snippets-completion' to `always'.

Buffers that are already open keep the old character until their major
mode is set again."
  :type '(choice (const :tag "No trigger character" nil)
                 (character :tag "Character"))
  :group 'helheim-snippets)

(defcustom helheim-snippets-completion 'trigger
  "Where snippets appear in the completion menu.
`trigger'  Only after `helheim-snippets-trigger'.
`always'   Also in the menu that opens while you type a word.  Emacs asks
           one completion source at a time, and snippets are asked first:
           whenever a snippet key starts with the word typed, the menu
           holds snippets only and the language server's or the mode's
           own candidates are missing.
nil        Never: snippets are inserted with \\[yas-insert-snippet] or by
           typing a key and expanding it.

Buffers that are already open keep the old setting until their major
mode is set again."
  :type '(choice (const :tag "After the trigger character" trigger)
                 (const :tag "Also while typing a word" always)
                 (const :tag "Never" nil))
  :group 'helheim-snippets)

;;; Config

(setup yasnippet
  (:install t)
  ;; The default snippet directory is under `user-emacs-directory', which
  ;; Helheim points at var/ and use for generated files only.
  (let ((dir (expand-file-name "snippets" helheim-root-directory)))
    (:setopt yas-snippet-dirs (list dir))
    (when (member dir (ensure-list yas-snippet-dirs))
      (make-directory dir t)))
  (:setopt yas-verbosity (if debug-on-error 3 2)
           yas-wrap-around-region t)
  (yas-global-mode)
  ;; (:hook (prog-mode
  ;;         text-mode
  ;;         conf-mode) yas-minor-mode-on)
  ;;
  (:after-load
    (:keymap yas-minor-mode-map
      (:unbind
        "C-c & C-s"
        "C-c & C-n"
        "C-c & C-v"
        "C-c &") ; `org-mark-ring-goto' in Org buffers
      (:bind
        "C-c i i" '("insert snippet" . yas-insert-snippet)
        "C-c i n" '("create new snippet" . yas-new-snippet)
        "C-c i v" '("visit snippet" . yas-visit-snippet-file))))
  ;;
  (with-eval-after-load 'hippie-exp
    (add-to-list 'hippie-expand-try-functions-list 'yas-hippie-try-expand)))

(setup yasnippet-capf
  (:install t)
  ;; How far back `thing-at-point-looking-at' scans for the word to complete.
  ;; The default, nil, makes search till `point-min' on every keystroke.
  (:setopt yasnippet-capf-max-search-distance 20)
  (:hook (prog-mode-hook
          text-mode-hook
          conf-mode-hook
          lsp-completion-mode-hook) helheim-yas-setup-capf))

(defun helheim-yas-setup-capf ()
  "Show snippets in this buffer's completion menu.
`helheim-snippets-completion' says where and `helheim-snippets-trigger'
after which character.  Calling it again applies changed options."
  (remove-hook 'completion-at-point-functions #'helheim-yas-trigger-capf t)
  (remove-hook 'completion-at-point-functions #'helheim-yas-capf t)
  (when helheim-snippets-completion
    (when helheim-snippets-trigger
      ;; Make Corfu open right after the trigger.  Added to the triggers
      ;; that are already there, which the user or another module set.
      (let ((current (or (bound-and-true-p corfu-auto-trigger) ""))
            (trigger (char-to-string helheim-snippets-trigger)))
        (unless (string-search trigger current)
          (setq-local corfu-auto-trigger (concat current trigger))))
      (add-hook 'completion-at-point-functions #'helheim-yas-trigger-capf -100 t))
    (when (eq helheim-snippets-completion 'always)
      (add-hook 'completion-at-point-functions #'helheim-yas-capf -90 t))))

;;; .
(provide 'helheim-snippets)
;;; helheim-snippets.el ends here
