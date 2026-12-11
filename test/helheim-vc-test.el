;;; helheim-vc-test.el --- Version control modules -*- lexical-binding: t; -*-

(require 'ert)
(require 'cl-lib)
(require 'hel)
(require 'helheim-setup)

(defvar helheim-package-manager)
(defvar diff-hl-command-map)
(defvar dired-mode-hook)
(declare-function helheim-diff-hl-clear-repeat-maps "helheim-diff-hl")
(let ((helheim-package-manager nil)) ; Dependencies are already on the test load path.
  (require 'helheim-diff-hl))

(ert-deftest helheim-diff-hl-dired-skips-remote-directories ()
  "Dired gets the remote-safe variant of the diff-hl mode."
  (should (memq 'diff-hl-dired-mode-unless-remote dired-mode-hook))
  (should-not (memq 'diff-hl-dired-mode dired-mode-hook)))

(ert-deftest helheim-diff-hl-commands-are-not-repeatable ()
  "No command of `diff-hl-command-map' keeps the repeat map diff-hl gave it."
  (skip-unless (require 'diff-hl nil t))
  (let (commands)
    (map-keymap (lambda (_key cmd) (when (symbolp cmd) (push cmd commands)))
                diff-hl-command-map)
    (should commands)
    (dolist (cmd commands)
      (should-not (get cmd 'repeat-map))))
  ;; A repeat map that someone else set is left alone.
  (put 'diff-hl-next-hunk 'repeat-map 'helheim-vc-test-map)
  (unwind-protect
      (progn (helheim-diff-hl-clear-repeat-maps)
             (should (eq (get 'diff-hl-next-hunk 'repeat-map)
                         'helheim-vc-test-map)))
    (put 'diff-hl-next-hunk 'repeat-map nil)))

(provide 'helheim-vc-test)
;;; helheim-vc-test.el ends here
