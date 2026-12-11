;;; helheim-llm-test.el --- agent-shell and MCP server modules -*- lexical-binding: t; -*-

(require 'ert)
(require 'cl-lib)
(require 'hel)
(require 'helheim-setup)

(defvar helheim-package-manager)
(defvar helheim-initial-deferred-task-timeout)
(defvar helheim-mcp-server-autostart)
(defvar helheim-agent-shell-display-rule)
(defvar agent-shell-display-action)
(declare-function helheim-mcp-server-autostart-p "helheim-mcp-server")

(defun helheim-llm-test--mcp-starts (autostart daemon)
  "Load the MCP module; return how often it started the server.
AUTOSTART is the value of `helheim-mcp-server-autostart', and DAEMON
says whether Emacs pretends to be a daemon."
  (let ((helheim-package-manager nil)   ; Dependencies are on the load path.
        (helheim-initial-deferred-task-timeout nil) ; Run `:defer' bodies now.
        (helheim-mcp-server-autostart autostart)
        (starts 0))
    (cl-letf (((symbol-function 'mcp-server-start)
               (lambda (&rest _) (cl-incf starts)))
              ((symbol-function 'daemonp) (lambda () daemon)))
      (load "helheim-mcp-server" nil t))
    starts))

(ert-deftest helheim-mcp-server-autostart-follows-the-option ()
  "The server is never really started here: its start function is replaced."
  (should (= (helheim-llm-test--mcp-starts nil nil) 0))
  (should (= (helheim-llm-test--mcp-starts nil t) 0))
  (should (= (helheim-llm-test--mcp-starts 'daemon nil) 0))
  (should (= (helheim-llm-test--mcp-starts 'daemon t) 1))
  (should (= (helheim-llm-test--mcp-starts t nil) 1))
  (should-not (featurep 'mcp-server)))

(ert-deftest helheim-mcp-server-has-no-leftover-advice ()
  (helheim-llm-test--mcp-starts nil nil)
  (dolist (fn '(mcp-server-transport-unix--start mcp-server-transport-tcp--start))
    (advice-mapc (lambda (advice _props)
                   (should-not (string-prefix-p "+mcp-server"
                                                (format "%s" advice))))
                 fn)))

(ert-deftest helheim-agent-shell-send-key-works-before-the-package-loads ()
  (let ((helheim-package-manager nil))
    (require 'helheim-agent-shell))
  (should-not (featurep 'agent-shell))
  (should (eq (key-binding (kbd "C-c a s")) 'agent-shell-send-dwim))
  ;; The package's own autoloads are absent in batch; this one is ours.
  (should (commandp 'agent-shell-send-dwim))
  (should (autoloadp (symbol-function 'agent-shell-send-dwim)))
  (should (equal (nth 1 (symbol-function 'agent-shell-send-dwim)) "agent-shell"))
  ;; agent-shell is not part of every profile.
  (when (locate-library "agent-shell")
    (should (locate-library (nth 1 (symbol-function 'agent-shell-send-dwim)))))
  (should (null agent-shell-display-action))
  (should (member helheim-agent-shell-display-rule display-buffer-alist)))

(provide 'helheim-llm-test)
;;; helheim-llm-test.el ends here
