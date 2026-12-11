;;; helheim-xref-lib.el                               -*- lexical-binding: t -*-
;;; Make Xref try all backends until the first one succeeds

(eval-when-compile (require 'cl-macs))
(require 'helheim-lib)
(require 'xref)

(defun helheim-xref--create-fetcher (kind)
  "Create a fetcher function for xref KIND.
Try the backends in `xref-backend-functions' in order and return a
function that returns the xrefs of the first backend that finds some for
the identifier at point.

A backend that signals an error counts as one that found nothing, and
the next one is tried: Eglot, for example, signals when its server
cannot answer the request.  If no backend finds anything, signal a
`user-error' that includes the last backend error, if there was one.

KIND is a symbol like `definitions' or `references': the backend method
called is xref-backend-KIND."
  (let ((method (intern (format "xref-backend-%s" kind)))
        (last-error nil))
    (or (cl-dolist (func (+hook-values 'xref-backend-functions))
          (condition-case err
              (when-let* ((backend (funcall func))
                          (identifier (xref-backend-identifier-at-point backend))
                          (xrefs (funcall method backend identifier)))
                (cl-return (lambda () xrefs)))
            ;; Not `quit': C-g stops the search.
            (error (setq last-error err))))
        (user-error "No %s found%s" kind
                    (if last-error
                        (format " (%s)" (error-message-string last-error))
                      "")))))

;;;###autoload
(defun helheim-xref-find-definitions ()
  "Find the definition of the identifier at point.

The original `xref-find-definitions' command tries all backends in
`xref-backend-functions' in order to \"find suitable for current context\".
The intended design seems to be that all possible backends for all
major modes are stored in a single global variable, and then `xref-find-backend'
selects an appropriate one.

In practice, however, `xref-find-backend' simply calls each function in
`xref-backend-functions' in order until it finds one that returns a symbol
\(`cl-defgeneric' will dispatch on). In practice typical get backend function
looks like this:

  (defun eglot-xref-backend ()
    \"Eglot xref backend.\"
    \\='eglot)

Such functions contain no logic of their own, so Xref always picks the
first backend in the list, and the rest are never tried.  Whoever first
puts on the lab coat becomes the doctor.

This command, in contrast, tries all registered backends in sequence until
the first one succeeds in finding definitions."
  (interactive)
  (xref--show-defs (helheim-xref--create-fetcher 'definitions) nil)
  (setq disable-point-adjustment t))

;;;###autoload
(defun helheim-xref-find-references ()
  "Find the references of the identifier at point.
Read the help of `helheim-xref-find-definitions' for the differences from
`xref-find-references'."
  (interactive)
  (xref--show-xrefs (helheim-xref--create-fetcher 'references) nil)
  (setq disable-point-adjustment t))

;;;###autoload
(defun helheim-xref-find-definitions-other-window ()
  "Like `helheim-xref-find-definitions' but switch to the other window."
  (interactive)
  (xref--show-defs (helheim-xref--create-fetcher 'definitions)
                   'window)
  (setq disable-point-adjustment t))

;;;###autoload
(defun helheim-xref-find-definitions-other-frame ()
  "Like `helheim-xref-find-definitions' but switch to the other frame."
  (interactive)
  (xref--show-defs (helheim-xref--create-fetcher 'definitions)
                   'frame)
  (setq disable-point-adjustment t))

;;; .
;; Its own feature: with (provide 'helheim-xref '(lib)), autoloading one of
;; the commands above would make a later (require 'helheim-xref) do nothing.
(provide 'helheim-xref-lib)
;;; helheim-xref-lib.el ends here
