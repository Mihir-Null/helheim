;;; helheim-keybindings-lib.el -*- lexical-binding: t -*-
;;; Commentary:
;;
;; Commands bound in helheim-keybindings.el. They are autoloaded, so this
;; file is loaded on first use.
;;
;; This file used to be called autoload.el, a name that shadowed Emacs's own
;; `autoload' library once this directory was on the `load-path'.
;;
;;; Code:

;;;###autoload
(defun helheim-keyboard-quit ()
  "Improved `keyboard-quit'."
  (interactive)
  (let ((inhibit-quit t))
    (cond ((< 0 (minibuffer-depth))
           (abort-recursive-edit))
          ;; don't abort macros
          ((not (or defining-kbd-macro
                    executing-kbd-macro))
           (keyboard-quit)))))

;;; .
(provide 'helheim-keybindings-lib)
;;; helheim-keybindings-lib.el ends here
