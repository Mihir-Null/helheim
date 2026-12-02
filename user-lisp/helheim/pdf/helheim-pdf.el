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
  (:setopt pdf-view-display-size 'fit-width
           ;; Render at the display's real resolution on HiDPI screens.
           pdf-view-use-scaling t
           pdf-view-resize-factor 1.1
           ;; Open the contents editor right after an annotation is created.
           pdf-annot-activate-created-annotations t))

;;;; Remember position

;; `save-place-mode' (enabled by `helheim-core') stores point, which is
;; meaningless in a PDF buffer. This makes it store the page and scroll
;; position instead.
(setup saveplace-pdf-view
  (:install t)
  (:after pdf-view)
  (:require t))

;;;; Windows

;; Outline, search results and annotation lists are navigation aids for the
;; document they were called from: show them beside it, never in its place.

;; Table of contents on the left, like a sidebar.
(add-to-list 'display-buffer-alist
             '((major-mode . pdf-outline-buffer-mode)
               (display-buffer-reuse-mode-window
                display-buffer-in-side-window)
               (side . left)
               (window-width . 0.25)
               (body-function . select-window)))

;; Result lists in another window, the same way `occur-mode' buffers open.
(add-to-list 'display-buffer-alist
             '((or (major-mode . pdf-occur-buffer-mode)
                   (major-mode . pdf-annot-list-mode))
               (display-buffer-use-some-window display-buffer-pop-up-window)
               (inhibit-same-window . t)
               (body-function . select-window)))

;;; .
(provide 'helheim-pdf)
;;; helheim-pdf.el ends here
