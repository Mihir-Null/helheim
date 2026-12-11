;;; helheim-edit-indirect-lib.el                      -*- lexical-binding: t -*-
;;; Commentary:
;;
;; Introduce the `helheim-edit-region-indirect' command, which differs from
;; `hel-narrow-to-region-indirectly' which clones buffer indirectly with
;; narrowing in that the text properties are not shared, so the parent buffer
;; major mode and the edit-indirect buffer major mode will not be able to tread
;; on each other's toes by setting up potentially conflicting text properties,
;; which happens surprisingly often when the font-lock mode is used.
;;
;; When done, exit with `edit-indirect-commit', which will remove the original
;; region and replace it with the edited version; or with `edit-indirect-abort',
;; which will drop the modifications.
;;
;; Edit-indirect buffers use the `edit-indirect-mode-map' keymap. Regions with
;; active edit-indirect buffers use the `edit-indirect-overlay-map' keymap.
;;
;; If there's already an edit-indirect buffer for region, use that. If there's
;; already an edit-indirect buffer active overlapping any portion of region, an
;; `edit-indirect-overlapping' error is signaled.
;;
;; The common indentation of the region is removed in the edit buffer and put
;; back on commit, see `helheim-edit-indirect-dedent'.
;;
;;; Code:

(require 'edit-indirect)

;; This file loads on the first use of one of its commands.  Until then
;; these two lines let `customize-group' find the group, and show it under
;; `helheim'.
;;;###autoload (custom-add-load 'helheim "helheim-edit-indirect-lib")
;;;###autoload (custom-add-load 'helheim-edit-indirect "helheim-edit-indirect-lib")
(defgroup helheim-edit-indirect nil
  "Edit a region in a separate buffer."
  :group 'helheim
  :prefix "helheim-edit-indirect-")

(defcustom helheim-edit-indirect-dedent t
  "Non-nil means remove the common indentation in the edit buffer.
`helheim-edit-region-indirect' then shows the region flush left and
indents it again when the changes are committed to the parent buffer.
This happens only when the region starts at the beginning of a line.

It does not affect edit-indirect buffers created by other commands, such
as `markdown-edit-code-block', which handle indentation themselves."
  :type 'boolean
  :group 'helheim-edit-indirect)

(defvar-local helheim-edit-indirect--initialized nil
  "Non-nil in buffers set up by `helheim-edit-region-indirect'.")
(put 'helheim-edit-indirect--initialized 'permanent-local t)

;;;###autoload
(defun helheim-edit-region-indirect (&optional ask-mode)
  "Copy region without text properties, to a separate buffer.
With \\[universal-argument] (ASK-MODE non-nil) ask which major mode to
use in the edit-indirect buffer; otherwise use the current major mode.

The region is copied, without text properties, to a separate buffer. When done,
exit with `edit-indirect-commit', which will remove the original region and
replace it with the edited version; or with `edit-indirect-abort', which will
drop the modifications.

When `helheim-edit-indirect-dedent' is non-nil, the indentation common
to all lines of the region is removed in the edit buffer and restored on
commit.

This differs from `hel-narrow-to-region-indirectly' which clones buffer
indirectly with narrowing in that the text properties are not shared, so the
parent buffer major mode and the edit-indirect buffer major mode will not be
able to tread on each other's toes by setting up potentially conflicting text
properties, which happens surprisingly often when the font-lock mode is used.

Edit-indirect buffers use the `edit-indirect-mode-map' keymap. Regions with
active edit-indirect buffers use the `edit-indirect-overlay-map' keymap.

If there's already an edit-indirect buffer for region, use that. If there's
already an edit-indirect buffer active overlapping any portion of region, an
`edit-indirect-overlapping' error is signaled."
  (interactive "P")
  (unless (use-region-p) (user-error "No region selected"))
  (let* ((beg (region-beginning))
         (end (region-end))
         ;; Read the mode first: quitting the prompt must not leave an
         ;; edit-indirect buffer behind.
         (mode (if ask-mode
                   (helheim-edit-indirect--read-mode)
                 major-mode))
         (at-bol (save-excursion (goto-char beg) (bolp)))
         (name (or buffer-file-name
                   list-buffers-directory))
         (directory default-directory)
         (lexical lexical-binding))
    (deactivate-mark)
    (let* ((buffer (edit-indirect-region beg end))
           (new (not (buffer-local-value 'helheim-edit-indirect--initialized
                                         buffer))))
      (switch-to-buffer buffer)
      ;; An existing edit buffer for this region is only shown again.
      (when new
        (funcall mode)
        (setq helheim-edit-indirect--initialized t)
        (setq list-buffers-directory name)
        (setq-local default-directory directory)
        (setq-local lexical-binding lexical)
        (setq-local header-line-format
                    (substitute-command-keys
                     "Commit with \\[edit-indirect-commit], abort with \\[edit-indirect-abort]"))
        (when (and helheim-edit-indirect-dedent at-bol)
          (helheim-edit-indirect--dedent))
        (set-buffer-modified-p nil)
        (goto-char (point-min))))))

(defun helheim-edit-indirect--read-mode ()
  "Read a major mode with completion, defaulting to the current one."
  (intern (completing-read
           (format-prompt "Major mode" major-mode)
           (mapcar #'symbol-name (apropos-internal "-mode\\'" #'commandp))
           nil t nil nil
           (symbol-name major-mode))))

(defvar edit-indirect--overlay)

(defun helheim-edit-indirect--dedent ()
  "Remove the common indentation of the current edit-indirect buffer.
The amount is remembered on the parent's overlay, so that
`helheim-edit-indirect--reindent' can restore it after a commit."
  (let ((indentation (helheim-common-indentation)))
    (when (> indentation 0)
      (indent-rigidly (point-min) (point-max) (- indentation))
      (overlay-put edit-indirect--overlay
                   'helheim-edit-indirect-indentation indentation))))

(defun helheim-edit-indirect--reindent (beg end)
  "Indent the committed text between BEG and END in the parent buffer.
Does nothing unless `helheim-edit-indirect--dedent' removed indentation
from this region."
  (when-let* ((indentation
               (seq-some (lambda (overlay)
                           (overlay-get overlay
                                        'helheim-edit-indirect-indentation))
                         (overlays-in beg end))))
    (indent-rigidly beg end indentation)))

(add-hook 'edit-indirect-after-commit-functions
          #'helheim-edit-indirect--reindent)

(defun helheim-common-indentation ()
  "Return the common indentation of all non-blank lines in the buffer.
Return 0 when the buffer has no such line."
  (save-excursion
    (goto-char (point-min))
    (let (indentation)
      (while (not (eobp))
        (unless (looking-at-p "[ \t]*$")
          (setq indentation (min (or indentation most-positive-fixnum)
                                 (current-indentation))))
        (forward-line))
      (or indentation 0))))

;;; .
(provide 'helheim-edit-indirect-lib)
;;; helheim-edit-indirect-lib.el ends here
