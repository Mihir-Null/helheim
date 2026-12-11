;;; early-local.el --- Early settings for this machine -*- lexical-binding: t; -*-
;;
;; Copy this file to early-local.el (next to early-init.el) and edit it.
;; early-local.el is not tracked by git. early-init.el loads it before
;; the first frame exists and before any package is loaded, so only plain
;; `setq' and `push' make sense here. Everything else belongs in init.el.
;; Every example is commented out: remove the ";; " to use one.

;; Keep some of the interface elements Helheim hides. Any of:
;; menu-bar tool-bar tooltips dialogs context-menu
;; (setq helheim-emacs-ui-elements '(menu-bar context-menu))

;; Size and position of every new frame (columns x lines).
;; (push '(width . 140) default-frame-alist)
;; (push '(height . 45) default-frame-alist)

;; Start every frame maximized.
;; (push '(fullscreen . maximized) default-frame-alist)

;; Do not open the first frame in the colors that init.el saved from the
;; last theme (the `helheim-save-startup-colors' line there).
;; (setq helheim-startup-colors-file nil)

;; Chase a startup problem: show warnings and enter the debugger.
;; (setq debug-on-error t
;;       warning-minimum-level :warning)

;;; early-local.el ends here
