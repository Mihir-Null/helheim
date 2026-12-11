;;; helheim-terminal-test.el --- Terminal modules -*- lexical-binding: t; -*-

(require 'ert)
(require 'hel)
(require 'helheim-setup)
(require 'project)

(defvar helheim-package-manager)

(defun helheim-terminal-test--load-vterm ()
  "Load the vterm module without installing or loading vterm."
  (let ((helheim-package-manager nil))
    (load "helheim-vterm" nil t)))

(ert-deftest helheim-vterm-is-not-loaded-at-startup-and-has-keys ()
  (skip-unless (bound-and-true-p module-file-suffix))
  (let ((saved (keymap-lookup mode-specific-map "o t")))
    (unwind-protect
        (progn
          (keymap-set mode-specific-map "o t" nil)
          (helheim-terminal-test--load-vterm)
          (should-not (featurep 'vterm))
          (should-not (featurep 'hel-vterm))
          (should (eq (key-binding (kbd "C-c o T")) 'vterm))
          (should (eq (key-binding (kbd "C-c o t")) 'vterm))
          (should (member '(derived-mode . vterm-mode)
                          project-kill-buffer-conditions))
          ;; Another terminal module owns the key: it is left alone.
          (keymap-set mode-specific-map "o t" 'ghostel)
          (helheim-terminal-test--load-vterm)
          (should (eq (key-binding (kbd "C-c o t")) 'ghostel))
          (should (eq (key-binding (kbd "C-c o T")) 'vterm)))
      (keymap-set mode-specific-map "o t" saved))))

(provide 'helheim-terminal-test)
;;; helheim-terminal-test.el ends here
