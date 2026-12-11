;;; helheim-agent-shell.el -*- lexical-binding: t; no-byte-compile: t -*-

(setup agent-shell
  (:install t)
  ;; agent-shell does not autoload this one, and the key should work
  ;; before the first session exists.
  (:command agent-shell-send-dwim)
  ;; The module's default; `helheim-agent-shell-display-rule' decides where
  ;; the buffers go.  Set your own value after the `require'.
  (:setopt agent-shell-display-action nil)
  (:global-bind
    "C-c a RET" 'agent-shell
    "C-c a n"   '("new agent-shell" . agent-shell-new-shell)
    "C-c a w"   '("new worktree agent-shell" . agent-shell-new-worktree-shell)
    "C-c a s"   '("send region or buffer" . agent-shell-send-dwim))
  (:after-load
    (:keymap agent-shell-mode-map
      (:bind :state normal
        ", ," 'agent-shell-prompt-compose
        "z '" 'agent-shell-prompt-compose)
      (:bind
        "C-c RET" 'dired-jump))))

;;;; Display buffer logic

(defvar helheim-agent-shell-display-rule
  '((or (major-mode . agent-shell-mode)
        (major-mode . agent-shell-viewport-view-mode)
        (major-mode . agent-shell-viewport-edit-mode))
    (display-buffer-reuse-mode-window
     display-buffer-pop-up-window)
    (mode . (agent-shell-mode
             agent-shell-viewport-view-mode
             agent-shell-viewport-edit-mode)))
  "The entry this module adds to `display-buffer-alist'.
It opens the first `agent-shell' buffer in another window and all later
ones in the window that already shows one.  To drop it:
  (setq display-buffer-alist
        (delete helheim-agent-shell-display-rule display-buffer-alist))")

(add-to-list 'display-buffer-alist helheim-agent-shell-display-rule)

;;; .
(provide 'helheim-agent-shell)
;;; helheim-agent-shell.el ends here
