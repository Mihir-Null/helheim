;;; helheim-pdf.el                -*- lexical-binding: t; no-byte-compile: t -*-
;;; Commentary:
;;
;; PDF reading with `pdf-tools': rendering, search, outline, annotations and
;; remembered reading position. Works on its own; Org integration (org-noter,
;; PDF links, org-remark) lives in `helheim-org-reading'.
;;
;; Hel keys for `pdf-view-mode' and friends come from hel-collection.
;;
;;; Code:
;;;; pdf-tools

(setup pdf-tools
  (:install t)
  ;; `pdf-loader-install' only registers `pdf-view-mode' for PDF files and
  ;; defers loading pdf-tools (and building the `epdfinfo' server, if it is
  ;; missing) until the first PDF is opened.
  (:after-init (pdf-loader-install))
  ;; Upstream defaults already fit pages to the window width and render at
  ;; the display's real resolution on HiDPI screens.
  (:setopt pdf-view-resize-factor 1.1
           ;; Open the contents editor right after an annotation is created.
           pdf-annot-activate-created-annotations t
           ;; Table of contents on the left, like a sidebar. `pdf-outline'
           ;; selects it, unless called with a prefix argument or the mouse.
           pdf-outline-display-buffer-action
           '((display-buffer-reuse-mode-window display-buffer-in-side-window)
             (side . left)
             (window-width . 0.25))))

;;;; Remember position

;; `save-place-mode' (enabled by `helheim-core') stores point, which is
;; meaningless in a PDF buffer. This makes it store the page and scroll
;; position instead.
(setup saveplace-pdf-view
  (:install t)
  (:after pdf-view)
  (:require t))

;;;; Windows

;; Search results are a navigation aid for the document they come from:
;; show them beside it, never in its place. Like `occur', `pdf-occur'
;; leaves the document window selected. (The annotation list already opens
;; in another window by default; see `pdf-annot-list-display-buffer-action'.)
(add-to-list 'display-buffer-alist
             '((major-mode . pdf-occur-buffer-mode)
               (display-buffer-use-some-window display-buffer-pop-up-window)
               (inhibit-same-window . t)))

;;; .
(provide 'helheim-pdf)
;;; helheim-pdf.el ends here
