;;; helheim-mcp-server.el         -*- lexical-binding: t; no-byte-compile: t -*-

(defgroup helheim-mcp-server nil
  "Helheim's setup of the Emacs MCP server."
  :group 'helheim
  :prefix "helheim-mcp-server-")

(defcustom helheim-mcp-server-autostart t
  "When the MCP server starts by itself.
t         in every Emacs, when it is first idle after startup;
`daemon'  only in an Emacs that runs as a daemon;
nil       never: start it with \\[mcp-server-start].

A second Emacs that starts the server finds the socket taken; see
`mcp-server-socket-conflict-resolution'."
  :type '(choice (const :tag "Always" t)
                 (const :tag "Only in a daemon" daemon)
                 (const :tag "Never" nil))
  :group 'helheim-mcp-server)

(defun helheim-mcp-server-autostart-p ()
  "Return non-nil if `helheim-mcp-server-autostart' asks for a start now."
  (pcase helheim-mcp-server-autostart
    ('daemon (and (daemonp) t))
    (value (and value t))))

(setup mcp-server
  (:install mcp-server :host github :repo "rhblind/emacs-mcp-server"
            :files ("*.el" "tools/*.el" "mcp-wrapper.py" "mcp-wrapper.sh"))
  ;; Ask in the minibuffer before a dangerous operation instead of
  ;; refusing it.
  (:setopt mcp-server-security-prompt-for-permissions t)
  (with-eval-after-load 'org
    (:setopt mcp-server-emacs-tools-org-allowed-roots (list org-directory)
             mcp-server-emacs-tools-org-auto-save t))
  (:defer
    (when (helheim-mcp-server-autostart-p)
      (mcp-server-start))))

;;; .
(provide 'helheim-mcp-server)
;;; helheim-mcp-server.el ends here
