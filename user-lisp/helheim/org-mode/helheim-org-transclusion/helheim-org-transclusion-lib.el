;;; helheim-org-transclusion-lib.el                   -*- lexical-binding: t -*-

(require 'org-transclusion)

;;; Save while in live-sync

;; Upstream removes its save hooks for the whole live-sync session, so
;; saving then (":w", or "Z Z" one line outside the live-sync region)
;; would write the rendered text over the "#+transclude:" line.

(defun helheim-org-transclusion-exit-live-sync-h ()
  "Exit live-sync in the current buffer before it is saved.
Then strip the transclusions, as upstream's save hook would have."
  (when-let* ((pos (seq-some (lambda (ov)
                               (and (eq (overlay-buffer ov) (current-buffer))
                                    (save-excursion
                                      (goto-char (overlay-start ov))
                                      (and (org-transclusion-within-live-sync-p)
                                           (point)))))
                             text-clone-overlays)))
    ;; `before-save-hook' is already running without upstream's function,
    ;; which exiting live-sync adds back only for the next save.
    (let ((pending (memq #'org-transclusion-before-save-buffer before-save-hook)))
      (save-excursion
        (goto-char pos)
        (org-transclusion-live-sync-exit))
      (unless pending
        (org-transclusion-before-save-buffer)))))

(defun helheim-org-transclusion-save-guard-h ()
  "Install `helheim-org-transclusion-exit-live-sync-h' in the buffer."
  (if org-transclusion-mode
      (add-hook 'before-save-hook #'helheim-org-transclusion-exit-live-sync-h -50 t)
    (remove-hook 'before-save-hook #'helheim-org-transclusion-exit-live-sync-h t)))

;;; .
(provide 'helheim-org-transclusion '(lib))
;;; helheim-org-transclusion-lib.el ends here
