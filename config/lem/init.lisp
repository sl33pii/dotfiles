;;;; ~/.config/lem/init.lisp
;;;;
;;;; Lem a la altura de mi Emacs, solo para C y Rust.  Seis secciones, una por
;;;; cada cosa que uso (vi, proyectos, git, directorios, terminal, C/Rust), más
;;;; una sección 0 de entorno.  Cada bloque dice qué hace y qué pieza de
;;;; ~/.emacs.d sustituye.  La tabla de teclas y lo que falta están en
;;;; lem-setup/lem-vs-emacs.md (repo systems-ladder).
;;;;
;;;; Lem carga este archivo al arrancar, en el paquete LEM-USER.  Nada de esto
;;;; toca ~/common-lisp/lem.  Los nombres con "::" son símbolos internos de Lem
;;;; (no exportados): son lo primero que puede romperse al actualizar Lem.

(in-package :lem-user)

;;; ---------------------------------------------------------------------------
;;; 0. Entorno
;;; ---------------------------------------------------------------------------

;; PATH.  Sustituye a exec-path-from-shell (core/bonk-shell.el).  Si Lem se
;; lanza desde el escritorio y no desde una shell, ~/.cargo/bin no está en el
;; PATH y no encuentra rust-analyzer, rustfmt ni cargo.  Se añaden aquí los
;; directorios que faltan (si existen), sin arrancar una shell.
(defun bonk/add-to-path (directory)
  "Pone DIRECTORY (relativo a HOME) al principio del PATH si existe y no está."
  (let* ((dir (string-right-trim
               "/" (uiop:native-namestring
                    (merge-pathnames directory (user-homedir-pathname)))))
         (path (or (uiop:getenv "PATH") "")))
    (when (and (uiop:directory-exists-p dir)
               (not (member dir (uiop:split-string path :separator ":")
                            :test #'string=)))
      (setf (uiop:getenv "PATH") (format nil "~A:~A" dir path)))))

(bonk/add-to-path ".local/bin/")
(bonk/add-to-path ".cargo/bin/")

;; Librerías nativas propias.  Las compila lem-setup/build-native-libs.sh en
;; ~/.local/lib/lem/ (ahí se explica cada una).  Si falta el archivo, Lem
;; arranca igual y usa lo que traiga.
(defun bonk/native-library (name)
  "La ruta de NAME en ~/.local/lib/lem/, o NIL si no existe."
  (probe-file (merge-pathnames (format nil ".local/lib/lem/~A" name)
                               (user-homedir-pathname))))

(defun bonk/init-warning (control &rest arguments)
  "Apunta un aviso que Lem enseña al arrancar en el buffer *EDITOR WARNINGS*."
  (push (format nil "init.lisp: ~?" control arguments)
        lem-core::*editor-warnings*))

;; libasyncprocess.so: con ella Lem lanza los servidores LSP (sección 6).  El
;; binario precompilado para aarch64 que carga Lem es viejo: su proceso
;; auxiliar acaba con exit(), eso ejecuta un manejador de Mesa (la carga SDL2)
;; que se queda colgado, y Lem entero se congelaba al abrir un archivo de C o
;; de Rust.  Aquí se cambia por una compilada del código actual, que usa
;; _exit().
(let ((library (bonk/native-library "libasyncprocess.so")))
  (when library
    (handler-case
        (progn
          (cffi:close-foreign-library 'async-process::async-process)
          (cffi:load-foreign-library library))
      (error (e)
        (ignore-errors (cffi:load-foreign-library 'async-process::async-process))
        (bonk/init-warning "no pude cambiar libasyncprocess.so: ~A" e)))))

;; terminal.so: la parte nativa de la terminal (sección 5).  El binario de Lem
;; se compiló sin ella porque Aurora no trae libvterm, así que `M-x terminal'
;; no existía.
(let ((library (bonk/native-library "terminal.so")))
  (when library
    (handler-case (cffi:load-foreign-library library)
      (error (e)
        (bonk/init-warning "no pude cargar terminal.so: ~A" e)))))

;; Fuente: la misma que foot (`monospace_font' en fontconfig es JetBrainsMono
;; Nerd Font Mono), con sus iconos: el prompt de zsh usa glifos de Nerd Font
;; que la fuente que trae Lem no tiene (salían como cajas con una X).  Solo
;; para la ventana SDL2.  El tamaño no se toca: C-+ y C-- lo cambian y Lem lo
;; recuerda.  Se guarda en los ajustes de Lem para que el siguiente arranque
;; ya abra con ella.
;; El archivo se le pregunta a fontconfig (fc-match), que sabe dónde la instaló
;; cada máquina: el paquete de la distro, ~/.local/share/fonts, etc.
#+lem-sdl2
(defun bonk/nerd-font-file (style)
  "El archivo de JetBrainsMono Nerd Font Mono en STYLE (\"Regular\", \"Bold\")
según fontconfig, o NIL si no está instalada."
  (let* ((line (ignore-errors
                (uiop:run-program
                 (list "fc-match" "-f" "%{family}|%{file}"
                       (format nil "JetBrainsMono Nerd Font Mono:style=~A" style))
                 :output '(:string :stripped t))))
         (bar (and line (position #\| line))))
    ;; fc-match siempre contesta algo: si la fuente falta, da otra familia.
    (and bar
         (search "JetBrainsMono" (subseq line 0 bar))
         (probe-file (subseq line (1+ bar))))))

#+lem-sdl2
(let* ((regular (bonk/nerd-font-file "Regular"))
       (bold (bonk/nerd-font-file "Bold")))
  (cond ((not (and regular bold))
         (bonk/init-warning "fontconfig no encuentra JetBrainsMono Nerd Font Mono (fc-match)"))
        (t
         (let ((regular (namestring regular))
               (bold (namestring bold)))
           (unless (equal (lem:config :sdl2-normal-font) regular)
             (setf (lem:config :sdl2-normal-font) regular))
           (unless (equal (lem:config :sdl2-bold-font) bold)
             (setf (lem:config :sdl2-bold-font) bold))
           ;; Si la ventana ya se abrió con otra fuente, se cambia ahora.
           (lem-sdl2/display:with-display (display)
             (unless (equal (namestring
                             (lem-sdl2/font::font-config-latin-normal-file
                              (lem-sdl2/display:display-font-config display)))
                            regular)
               (let ((config (lem-sdl2/font:make-font-config
                              :latin-normal-file regular
                              :latin-bold-file bold)))
                 ;; Sin tamaño: se queda el que tenga la ventana.
                 (setf (lem-sdl2/font:font-config-size config) nil)
                 (lem-sdl2/display:with-renderer (display)
                   (lem-sdl2/display:change-font display config nil)))))))))

;; --- Iconos --------------------------------------------------------------------
;; Todos los iconos salen de la Nerd Font, como en foot.  Lem traía tres cosas
;; que los rompían:
;;
;; 1) Dibuja U+E000..U+E0FF como "\0".."\255" en rojo (ahí guarda los bytes
;;    que no son UTF-8 válido), y en ese rango están los glifos powerline
;;    (U+E0A0..U+E0D7: la rama de git, los separadores de los prompts) y los
;;    pomicons (U+E000..U+E00A).  Se sacan esos dos tramos de la tabla; a
;;    cambio, en un archivo binario los bytes A0..D7 se ven como glifos.
(dolist (range '((#xE000 . #xE00A) (#xE0A0 . #xE0D7)))
  (loop :for code :from (car range) :to (cdr range)
        :do (remhash (code-char code)
                     lem/common/character/string-width-utils::*char-replacement*)))

;; 2) Sus iconos de archivo (all-the-icons: octicons, file-icons, material)
;;    usan codepoints privados que en una Nerd Font son otro icono.  Lem
;;    decide la fuente y el ancho solo por el carácter, así que en la terminal
;;    (yazi, un prompt, Claude) esos glifos salían cambiados por otro y de dos
;;    celdas, descuadrando la línea.  Se borran todos, y también el ancho
;;    doble de ▸ ▾ •, que en una terminal ocupan una celda.
(let ((codes lem/common/character/icon::*icon-code-table*)
      (names lem/common/character/icon::*icon-name-table*)
      (exts lem/common/character/icon::*icon-ext-table*))
  (maphash (lambda (code icon)
             (declare (ignore icon))
             ;; Quedan 📁 y 🔒, que son emoji de verdad.
             (unless (member code '(#x1F4C1 #x1F512))
               (remhash code codes)))
           codes)
  (clrhash exts)
  ;; Los directorios (sección 4) usan el icono de la Nerd Font según la
  ;; extensión, con la tabla de yazi (bonk-file-icons.sexp).  No se registran
  ;; en la tabla de códigos: así miden una celda en todas partes.
  (flet ((name-icon (name code)
           (setf (gethash name names)
                 (lem/common/character/icon::make-icon :name name :code code))))
    (name-icon "package" #xF487)        ; nf-oct-package (dashboard)
    (name-icon "file-text" #xF15C)      ; nf-fa-file_text (dashboard)
    (let ((table (merge-pathnames "bonk-file-icons.sexp" (lem-home))))
      (cond ((probe-file table)
             (loop :for (ext . code) :in (uiop:read-file-form table)
                   :for name := (format nil "bonk-ext-~A" ext)
                   :do (name-icon name code)
                       (setf (gethash ext exts) name)))
            (t
             (bonk/init-warning "no encuentro ~A: directorios sin iconos" table))))))

;; El dashboard trae tres iconos escritos a mano con codepoints de
;; all-the-icons; se cambian por los equivalentes de la Nerd Font.
(dolist (item lem-dashboard::*dashboard-layout*)
  (when (and (slot-exists-p item 'lem-dashboard::display-text)
             (slot-boundp item 'lem-dashboard::display-text))
    (setf (lem-dashboard::display-text item)
          (map 'string
               (lambda (char)
                 (case (char-code char)
                   (#xE908 (code-char #xE6B0)) ; Lisp
                   (#xF0C9 (code-char #xF02D)) ; libro (Getting Started)
                   (#xF011 (code-char #xF09B)) ; GitHub
                   (t char)))
               (lem-dashboard::display-text item)))))

;; El icono mide ahora una celda: hace falta un espacio antes del nombre.
#+sbcl
(sb-int:encapsulate
 'lem/common/character/icon:icon-string-by-ext 'bonk-icon-space
 (lambda (function ext)
   (let ((string (funcall function ext)))
     (and string (concatenate 'string string " ")))))

;; 3) SDL2_ttf no busca en otras fuentes: un carácter que no está en la Nerd
;;    Font ni en la CJK de Lem (⚒ del dashboard, símbolos sueltos) salía como
;;    una caja con una X.  Si la fuente elegida no tiene el glifo se prueba
;;    con estas, en orden.
#+lem-sdl2
(progn
  (defparameter *bonk-fallback-font-files*
    '("/usr/share/fonts/dejavu-sans-fonts/DejaVuSans.ttf"
      "/usr/share/fonts/google-noto/NotoSansSymbols2-Regular.ttf"
      "/usr/share/fonts/google-noto/NotoSansSymbols-Regular.ttf"
      "/usr/share/fonts/google-noto/NotoSansMath-Regular.ttf")
    "Fuentes de reserva para los caracteres que no tienen las de Lem.")

  (defvar *bonk-fallback-fonts* (make-hash-table :test 'equal)
    "(ARCHIVO . TAMAÑO) -> fuente abierta, o :none si no se pudo abrir.")

  (defun bonk/fallback-font (file size)
    (let* ((key (cons file size))
           (font (gethash key *bonk-fallback-fonts*)))
      (unless font
        (setf font (or (and (probe-file file)
                            (ignore-errors (sdl2-ttf:open-font file size)))
                       :none)
              (gethash key *bonk-fallback-fonts*) font))
      (and (not (eq font :none)) font)))

  (defmethod lem-sdl2/display:get-display-font :around
      ((display lem-sdl2/display::display) &key type bold character)
    (declare (ignore type bold))
    (let ((font (call-next-method)))
      (if (or (null character)
              (lem-sdl2/display::font-has-glyph-p font character))
          font
          (let ((size (lem-sdl2/font:font-config-size
                       (lem-sdl2/display:display-font-config display))))
            (or (loop :for file :in *bonk-fallback-font-files*
                      :for fallback := (bonk/fallback-font file size)
                      :when (and fallback
                                 (lem-sdl2/display::font-has-glyph-p fallback character))
                        :return fallback)
                font)))))

  ;; Lo que ya estuviera dibujado con la fuente equivocada.
  (lem-sdl2/display:with-display (display)
    (lem-sdl2/display:with-renderer (display)
      (lem-sdl2/text-surface-cache:clear-text-surface-cache))))

;; --- Posición del ratón ----------------------------------------------------------
;; Lem calcula la escala HiDPI una sola vez, al abrir la ventana, dividiendo
;; los píxeles del renderer entre el tamaño de la ventana.  En niri ese tamaño
;; todavía es el de arranque (900x800) y sale una escala sin sentido (1,66 x
;; 2,27), que redondea a 2.  Pero aquí SDL ya da el ratón en píxeles, así que
;; Lem lo situaba al doble de su posición: un clic caía en otra línea y, con
;; el puntero en la mitad derecha o de abajo de la ventana, la rueda no
;; encontraba ningún buffer debajo y no hacía nada.  Aquí la relación se
;; calcula en el momento, con el tamaño real.  (La escala de Lem no se toca:
;; también decide el tamaño de la fuente, y para eso el 2 es correcto.)
#+lem-sdl2
(progn
  (defmethod lem-sdl2/display:scaled-char-width :around
      ((display lem-sdl2/display::display) x)
    (let ((window-width (lem-sdl2/display::display-window-width display)))
      (if (plusp window-width)
          (floor (* x (lem-sdl2/display::display-width display))
                 (* window-width (lem-sdl2/display:display-char-width display)))
          (call-next-method))))

  (defmethod lem-sdl2/display:scaled-char-height :around
      ((display lem-sdl2/display::display) y)
    (let ((window-height (lem-sdl2/display::display-window-height display)))
      (if (plusp window-height)
          (floor (* y (lem-sdl2/display::display-height display))
                 (* window-height (lem-sdl2/display:display-char-height display)))
          (call-next-method)))))

;; --- Scroll con el touchpad ------------------------------------------------------
;; El frontend SDL2 de Lem solo mira la parte entera del evento de rueda.  Un
;; touchpad manda muchos eventos con fracciones de muesca: casi todos valen 0
;; y, cuando por fin suman 1, la ventana salta 3 líneas de golpe y arrastra el
;; cursor.  Aquí se lee el valor exacto (preciseY, que SDL trae desde 2.0.18),
;; se acumula y se desplaza por líneas enteras:
;;  - touchpad: el texto sigue a los dedos (1 unidad de SDL = 10 px de dedo);
;;  - rueda de ratón: `lem:*scroll-speed*' líneas por muesca, como antes;
;;  - el cursor acompaña a la vista para no salirse de la ventana, como en
;;    vim y en Emacs (ver `*bonk-scroll-keeps-cursor*' para lo contrario);
;;  - en la terminal sube por el historial, como antes.
;; No hay inercia: al levantar los dedos se para.
#+(and lem-sdl2 sbcl)
(progn
  (defparameter *bonk-trackpad-speed* 1.0
    "Multiplica el scroll del touchpad: 1.0 = el texto sigue a los dedos.")

  (defparameter *bonk-scroll-keeps-cursor* nil
    "Con T el scroll deja el cursor donde está aunque se salga de la ventana,
como en un editor gráfico; la vista vuelve a él en cuanto se mueve.")

  (defvar *bonk-scroll-log* nil
    "Archivo donde se apunta cada evento de rueda, o NIL.  Ver `bonk-scroll-log'.")

  (define-command bonk-scroll-log () ()
    "Empieza o deja de apuntar los eventos de scroll en ~/.cache/lem-scroll.log,
para ver qué manda el touchpad cuando el scroll va mal."
    (setf *bonk-scroll-log*
          (and (not *bonk-scroll-log*)
               (merge-pathnames ".cache/lem-scroll.log" (user-homedir-pathname))))
    (message (if *bonk-scroll-log*
                 "Apuntando el scroll en ~A"
                 "Ya no se apunta el scroll")
             *bonk-scroll-log*))

  (defvar *bonk-wheel-lock* (sb-thread:make-mutex :name "bonk wheel"))
  (defvar *bonk-wheel-precise* '()
    "Los preciseY de los eventos de rueda que SDL ha encolado y el bucle de
eventos de Lem aún no ha repartido, del más viejo al más nuevo.")
  (defvar *bonk-wheel-fraction* 0.0
    "Fracción de línea que falta por desplazar.")
  (defvar *bonk-wheel-pending* 0
    "Líneas acumuladas que el editor aún no ha desplazado.")
  (defvar *bonk-wheel-pending-time* 0
    "Cuándo se sumó por última vez a *bonk-wheel-pending*.")
  (defvar *bonk-wheel-trackpad-time* 0
    "Cuándo llegó el último evento de touchpad (internal-real-time).")

  ;; `on-mouse-wheel' de Lem no recibe preciseY, así que se apunta desde un
  ;; observador de eventos de SDL, que ve el evento entero al encolarse.
  ;; SDL_MouseWheelEvent: type en 0, preciseY (float) en el byte 32.
  (cffi:defcallback bonk-wheel-watch :int ((userdata :pointer) (event :pointer))
    (declare (ignore userdata))
    (when (= (cffi:mem-ref event :uint32) #x403) ; SDL_MOUSEWHEEL
      (let ((precise (cffi:mem-ref event :float 32)))
        (sb-thread:with-mutex (*bonk-wheel-lock*)
          (setf *bonk-wheel-precise*
                (last (append *bonk-wheel-precise* (list precise)) 256)))))
    0)

  (defvar *bonk-wheel-watch-installed* nil)
  (unless *bonk-wheel-watch-installed*
    (cffi:foreign-funcall "SDL_AddEventWatch"
                          :pointer (cffi:callback bonk-wheel-watch)
                          :pointer (cffi:null-pointer)
                          :void)
    (setf *bonk-wheel-watch-installed* t))

  (defclass bonk-wheel (lem-core::mouse-wheel) ()
    (:documentation "Un scroll ya convertido a líneas (en *bonk-wheel-pending*)."))

  ;; Los programas de pantalla completa (Claude Code, less, vim, htop) usan
  ;; la pantalla alternativa: lo que sale por arriba no va al historial de la
  ;; terminal, lo guardan ellos.  Una terminal de verdad les pasa la rueda
  ;; para que se desplacen solos; la de Lem no pasa el ratón, así que en
  ;; Claude Code el scroll se paraba en lo poco que hubiera de la shell.
  ;; Aquí se apunta qué ha pedido cada programa (libvterm lo avisa por
  ;; `cb-settermprop', que Lem solo usa para el título) y la rueda se manda
  ;; como él la espera.
  (defvar *bonk-terminal-modes* (make-hash-table :synchronized t)
    "Id de terminal -> (ALTSCREEN . RATÓN): si su programa está en la pantalla
alternativa y qué eventos de ratón ha pedido (0 = ninguno).")

  (sb-int:encapsulate
   'lem-terminal/terminal::cb-settermprop 'bonk-terminal-modes
   (lambda (function prop val id)
     (case prop
       (:vterm_prop_altscreen
        (let ((modes (or (gethash id *bonk-terminal-modes*) (cons nil 0))))
          (setf (gethash id *bonk-terminal-modes*)
                (cons (/= 0 (cffi:mem-ref val :int)) (cdr modes)))))
       (:vterm_prop_mouse
        (let ((modes (or (gethash id *bonk-terminal-modes*) (cons nil 0))))
          (setf (gethash id *bonk-terminal-modes*)
                (cons (car modes) (cffi:mem-ref val :int))))))
     (funcall function prop val id)))

  (defparameter *bonk-terminal-wheel-max* 40
    "Tope de eventos de rueda que se mandan a un programa de una vez.")

  (defun bonk/terminal-wheel (terminal lines column row)
    "Pasa un scroll de LINES líneas al programa de TERMINAL, si lo quiere: como
rueda del ratón sobre la celda COLUMN, ROW (formato SGR, el de `CSI ? 1006 h')
si pidió el ratón, o como flechas si solo está en la pantalla alternativa (lo
que hacen xterm y foot con less o man).  Devuelve T si se lo pasó."
    (destructuring-bind (altscreen . mouse)
        (or (gethash (lem-terminal/terminal::terminal-id terminal)
                     *bonk-terminal-modes*)
            '(nil . 0))
      (let ((count (min (abs lines) *bonk-terminal-wheel-max*)))
        (cond ((plusp mouse)
               ;; Botón 64 = rueda arriba, 65 = rueda abajo.
               (let ((sequence (format nil "~C[<~D;~D;~DM" (code-char 27)
                                       (if (minusp lines) 64 65)
                                       (1+ (max 0 column)) (1+ (max 0 row)))))
                 (dotimes (i count)
                   (loop :for char :across sequence
                         :do (lem-terminal/terminal:input-character terminal char))))
               t)
              (altscreen
               (dotimes (i count)
                 (lem-terminal/terminal:input-key
                  terminal (if (minusp lines)
                               lem-terminal/ffi::vterm_key_up
                               lem-terminal/ffi::vterm_key_down)))
               t)))))

  (defmethod lem-core::handle-mouse-event ((event bonk-wheel))
    ;; Todo lo acumulado de una vez: si el editor va lento, los eventos que
    ;; se juntan no hacen cola, se suman.
    (let ((lines (sb-thread:with-mutex (*bonk-wheel-lock*)
                   (shiftf *bonk-wheel-pending* 0))))
      (multiple-value-bind (window column row)
          (lem-core::focus-mouse-event-window event)
        (when (and window (/= lines 0))
          (let* ((buffer (window-buffer window))
                 (terminal-mode-p (eq (buffer-major-mode buffer)
                                      'lem-terminal/terminal-mode::terminal-mode))
                 (terminal (and terminal-mode-p
                                (lem-terminal/terminal-mode::buffer-terminal buffer))))
            (cond ((and terminal
                        (not (lem-terminal/terminal:process-exited-p terminal))
                        (bonk/terminal-wheel terminal lines column row)))
                  ;; La terminal enseña su historial con los comandos de scroll.
                  ((and *bonk-scroll-keeps-cursor* (not terminal-mode-p))
                   (lem:scroll-view window lines))
                  (t
                   (with-current-window window
                     (call-command (find-command "scroll-down") lines)))))))))

  (defun bonk/wheel-lines (display precise)
    "Las líneas (positivo = hacia el final) que desplaza un evento de rueda de
valor PRECISE, guardando la fracción que sobra para el siguiente."
    (let* ((now (get-internal-real-time))
           (trackpad-p (or (/= precise (fround precise))
                           ;; Un valor entero en medio de un gesto del
                           ;; touchpad también es suyo.
                           (< (- now *bonk-wheel-trackpad-time*)
                              (* 0.05 internal-time-units-per-second))))
           (delta (if trackpad-p
                      ;; La escala redondeada, que es la que Lem usa para
                      ;; el tamaño de la fuente (ver "Posición del ratón").
                      (/ (* precise 10 *bonk-trackpad-speed*
                            (round (first (lem-sdl2/display:display-scale display))))
                         (lem-sdl2/display:display-char-height display))
                      (* precise lem:*scroll-speed*))))
      (when trackpad-p
        (setf *bonk-wheel-trackpad-time* now))
      ;; Al cambiar de sentido no se arrastra lo que sobraba del otro.
      (when (minusp (* delta *bonk-wheel-fraction*))
        (setf *bonk-wheel-fraction* 0.0))
      (multiple-value-bind (lines fraction)
          (truncate (+ *bonk-wheel-fraction* delta))
        (setf *bonk-wheel-fraction* fraction)
        ;; SDL: positivo = hacia arriba.
        (- lines))))

  (sb-int:encapsulate
   'lem-sdl2::on-mouse-wheel 'bonk-precise-wheel
   (lambda (function display wheel-x wheel-y which direction)
     (declare (ignore function wheel-x which direction))
     (let* ((precise (or (sb-thread:with-mutex (*bonk-wheel-lock*)
                           (pop *bonk-wheel-precise*))
                         (float wheel-y)))
            (lines (bonk/wheel-lines display precise)))
       (when *bonk-scroll-log*
         (ignore-errors
          (with-open-file (log *bonk-scroll-log* :direction :output
                                                 :if-exists :append
                                                 :if-does-not-exist :create)
            (format log "~D sdl-y=~A preciseY=~A lineas=~D pendientes=~D escala=~A alto=~A~%"
                    (get-internal-real-time) wheel-y precise lines
                    *bonk-wheel-pending*
                    (lem-sdl2/display:display-scale display)
                    (lem-sdl2/display:display-char-height display)))))
       (unless (zerop lines)
         (lem-sdl2::show-cursor)
         (multiple-value-bind (x y) (sdl2:mouse-state)
           ;; Un evento por cada scroll: el primero que atienda el editor se
           ;; lleva todo lo acumulado y los demás no encuentran nada.  Lem
           ;; tira los eventos de ratón mientras espera una tecla (a medias
           ;; de `g g', con el menú del líder abierto): lo que quedó sin
           ;; atender de un gesto anterior se descarta, no se suma a este.
           (sb-thread:with-mutex (*bonk-wheel-lock*)
             (let ((now (get-internal-real-time)))
               (when (> (- now *bonk-wheel-pending-time*)
                        (* 0.3 internal-time-units-per-second))
                 (setf *bonk-wheel-pending* 0))
               (incf *bonk-wheel-pending* lines)
               (setf *bonk-wheel-pending-time* now)))
           (lem:send-event
            (make-instance 'bonk-wheel
                           :x (lem-sdl2/display:scaled-char-width display x)
                           :y (lem-sdl2/display:scaled-char-height display y)
                           :pixel-x x :pixel-y y
                           :wheel-x 0 :wheel-y 0))))))))

;; Números de línea en todos los buffers.  Sustituye a
;; display-line-numbers-mode de bonk/prog-mode-settings (core/bonk-ide.el).
(setf (variable-value 'lem/line-numbers:line-numbers :global) t)

;;; ---------------------------------------------------------------------------
;;; 1. Vim-mode  (sustituye a core/bonk-evil.el: evil, general, which-key)
;;; ---------------------------------------------------------------------------

(lem-vi-mode:vi-mode)

;; --- Ayuda emergente de teclas (which-key) ---------------------------------
;; Lem trae `transient': un keymap marcado con :show-p muestra abajo un popup
;; con sus teclas cuando se entra en él con un prefijo.  El retardo es el
;; mismo que tenía which-key (which-key-idle-delay 0.3).
(setf lem/transient:*transient-popup-delay* 300)
(setf lem/transient::*transient-popup-max-lines* 14)

(defun bonk/show-keys (keymap keyspec)
  "Hace que el prefijo KEYSPEC de KEYMAP muestre el popup de teclas.
Sirve para los prefijos que ya trae Lem (C-x, g, z...), que no lo muestran."
  (let* ((prefix (keymap-find keymap (lem-core::parse-keyspec keyspec)))
         (suffix (and prefix (lem-core::prefix-suffix prefix))))
    (when (typep suffix 'lem-core::keymap)
      (setf (getf (lem-core::keymap-properties suffix) :show-p) t))))

;; --- Tecla líder ------------------------------------------------------------
;; SPC como líder, igual que bonk/set-leader-keys (general.el).  En Lem el
;; líder es una variable; las teclas se atan como "Leader x".  Aquí todo el
;; mapa del líder es un keymap `transient' para que salga la ayuda de teclas.
;; Cada sección añade sus teclas con `bonk/leader'.
(setf (variable-value 'lem-vi-mode/leader:leader-key :global) "Space")

(lem/transient:define-transient *bonk-leader-keymap*
  :description "SPC")

(defvar *bonk-leader-groups* '()
  "Columnas del popup del líder: lista de (NOMBRE . KEYMAP).")

(defun bonk/leader-group (name)
  "Devuelve el keymap de la columna NAME del popup del líder (la crea si falta)."
  (or (cdr (assoc name *bonk-leader-groups* :test #'string=))
      (let ((keymap (lem/transient::parse-transient (list :description name))))
        (lem-core::keymap-add-child *bonk-leader-keymap* keymap t)
        (push (cons name keymap) *bonk-leader-groups*)
        keymap)))

(defun bonk/leader (group keys command description)
  "Ata KEYS (por ejemplo \"D D\") a COMMAND bajo el líder.
GROUP es la columna del popup donde sale, con su DESCRIPTION."
  (lem/transient:assign-transient-key
   (bonk/leader-group group) keys
   (list :suffix (list 'quote command) :description description)))

;; SPC en normal y visual.  C-SPC hace de líder también en insert (el
;; :global-prefix de general.el); en Lem C-SPC era `mark-set', que con vi-mode
;; no hace falta (la selección es `v').
(define-key lem-vi-mode:*normal-keymap* "Leader" *bonk-leader-keymap*)
(define-key lem-vi-mode:*visual-keymap* "Leader" *bonk-leader-keymap*)
(define-key lem-vi-mode:*normal-keymap* "C-Space" *bonk-leader-keymap*)
(define-key lem-vi-mode:*insert-keymap* "C-Space" *bonk-leader-keymap*)
;; En un terminal (Lem con ncurses) C-SPC llega como C-@.
(define-key lem-vi-mode:*normal-keymap* "C-@" *bonk-leader-keymap*)
(define-key lem-vi-mode:*insert-keymap* "C-@" *bonk-leader-keymap*)

;; --- Ventanas y buffers -----------------------------------------------------
(define-command bonk-window-far-left () ()
  "Va a la ventana de más a la izquierda (evil-window-far-left)."
  (loop :for before := (current-window)
        :do (window-move-left)
        :until (eq before (current-window))))

(define-command bonk-window-far-right () ()
  "Va a la ventana de más a la derecha (evil-window-far-right)."
  (loop :for before := (current-window)
        :do (window-move-right)
        :until (eq before (current-window))))

(define-command bonk-kill-this-buffer () ()
  "Mata el buffer actual sin preguntar cuál (kill-this-buffer)."
  (kill-buffer (current-buffer)))

(define-command bonk-kill-all-buffers () ()
  "Mata todos los buffers y deja uno vacío (close-all-buffers)."
  (let ((keep (make-buffer "*tmp*")))
    (switch-to-buffer keep)
    (dolist (buffer (buffer-list))
      (unless (eq buffer keep)
        (delete-buffer buffer)))))

(bonk/leader "ventanas" "h" 'lem-vi-mode/commands:vi-window-move-left "ventana izquierda")
(bonk/leader "ventanas" "j" 'lem-vi-mode/commands:vi-window-move-down "ventana de abajo")
(bonk/leader "ventanas" "k" 'lem-vi-mode/commands:vi-window-move-up "ventana de arriba")
(bonk/leader "ventanas" "l" 'lem-vi-mode/commands:vi-window-move-right "ventana derecha")
(bonk/leader "ventanas" "H" 'bonk-window-far-left "ventana más a la izquierda")
(bonk/leader "ventanas" "L" 'bonk-window-far-right "ventana más a la derecha")
(bonk/leader "ventanas" "v" 'lem-vi-mode/commands:vi-window-split-horizontally "dividir en vertical")
(bonk/leader "ventanas" "s" 'lem-vi-mode/commands:vi-window-split-vertically "dividir en horizontal")
(bonk/leader "ventanas" "c" 'lem-vi-mode/commands:vi-close "cerrar ventana")
(bonk/leader "buffers" "D D" 'bonk-kill-this-buffer "matar buffer")
(bonk/leader "buffers" "A" 'bonk-kill-all-buffers "matar todos los buffers")

;; --- Tema ---------------------------------------------------------------------
;; SPC t t elige el tema de color (choose-new-theme / counsel-load-theme).
;; Tab enseña la lista; Lem recuerda el elegido para el siguiente arranque.
(bonk/leader "aspecto" "t t" 'load-theme "elegir tema")

;; El tema "tinge": los colores del fondo de pantalla.  `tinge apply <imagen>`
;; escribe una paleta base16 en ~/.config/lem/tinge.sexp (plantilla lem.sexp de
;; tinge) y aquí se convierte en un tema más de la lista.  Es el tema por
;; defecto: se usa mientras no se elija otro a mano con SPC t t (Lem recuerda
;; el elegido), y se vuelve a él eligiendo "tinge" ahí mismo.  Con el tema
;; puesto, un `tinge apply` nuevo recolorea este Lem solo: un temporizador
;; mira la fecha del archivo cada dos segundos.  Sin paleta (tinge no se ha
;; usado en esta máquina), "tinge" es igual que el tema por defecto de Lem.
(defvar *bonk-tinge-palette-file* (merge-pathnames "tinge.sexp" (lem-home))
  "La paleta base16 que escribe tinge.")

(defvar *bonk-tinge-palette-date* nil
  "Fecha de `*bonk-tinge-palette-file*' cuando se leyó por última vez.")

(defun bonk/tinge-palette ()
  "La paleta de `*bonk-tinge-palette-file*' como plist (:base00 \"#rrggbb\" ...),
o NIL si el archivo no está o no tiene los dieciséis colores."
  (let ((palette (ignore-errors
                  (let ((*read-eval* nil))
                    (uiop:read-file-form *bonk-tinge-palette-file*)))))
    (flet ((color-p (key)
             (let ((color (ignore-errors (getf palette key))))
               (and (stringp color)
                    (= (length color) 7)
                    (char= (char color 0) #\#)
                    (every (lambda (c) (digit-char-p c 16)) (subseq color 1))))))
      (and (consp palette)
           (every #'color-p '(:base00 :base01 :base02 :base03 :base04 :base05
                              :base06 :base07 :base08 :base09 :base0a :base0b
                              :base0c :base0d :base0e :base0f))
           palette))))

(defun bonk/define-tinge-theme ()
  "Define el tema \"tinge\" con la paleta de tinge.  Devuelve T si la había."
  (let ((palette (bonk/tinge-palette))
        (macro (and (find-package :lem-base16-themes)
                    (find-symbol "DEFINE-BASE16-COLOR-THEME" :lem-base16-themes))))
    (when (and palette macro)
      (eval `(,macro "tinge" ,@palette))
      (setf *bonk-tinge-palette-date*
            (file-write-date *bonk-tinge-palette-file*))
      t)))

(unless (bonk/define-tinge-theme)
  ;; Que el tema exista siempre: si quedó elegido y falta la paleta, Lem no
  ;; debe fallar al arrancar.
  (define-color-theme "tinge" ("lem-default")))

(unless (lem:config :color-theme)
  (setf (lem:config :color-theme) "tinge"))

(defun bonk/tinge-refresh ()
  "Si tinge ha escrito una paleta nueva, redefine el tema y, si es el que está
puesto, lo vuelve a aplicar."
  (let ((date (and (probe-file *bonk-tinge-palette-file*)
                   (file-write-date *bonk-tinge-palette-file*))))
    (when (and date
               (not (eql date *bonk-tinge-palette-date*))
               (bonk/define-tinge-theme)
               (equal (current-theme) "tinge"))
      (load-theme "tinge" nil))))

(defvar *bonk-tinge-timer* nil)
(add-hook *after-init-hook*
          (lambda ()
            (unless *bonk-tinge-timer*
              (setf *bonk-tinge-timer*
                    (start-timer (make-timer 'bonk/tinge-refresh :name "bonk-tinge")
                                 2000 :repeat t)))))

;; --- Teclas de evil que Lem no trae igual -----------------------------------
;; C-g en insert vuelve a normal (define-key evil-insert-state-map "C-g").
(define-key lem-vi-mode:*insert-keymap* "C-g" 'lem-vi-mode/commands:vi-end-insert)

;; j/k por línea visual (evil-next-visual-line / evil-previous-visual-line).
;; En Lem eso son `g j' / `g k'; aquí se cambian por j/k.
(define-key lem-vi-mode:*motion-keymap* "j" 'lem-vi-mode/commands:vi-next-display-line)
(define-key lem-vi-mode:*motion-keymap* "k" 'lem-vi-mode/commands:vi-previous-display-line)

;; M-/ comenta o descomenta (evilnc-comment-or-uncomment-lines).  En Lem M-/
;; era `abbrev' (expandir palabra), que sigue en C-p en insert.
(define-key *global-keymap* "M-/" 'lem/language-mode:comment-or-uncomment-region)

;; Popup de teclas también para los prefijos de siempre.
(bonk/show-keys *global-keymap* "C-x")
(bonk/show-keys lem-vi-mode:*normal-keymap* "g")
(bonk/show-keys lem-vi-mode:*normal-keymap* "z")
(bonk/show-keys lem-vi-mode:*motion-keymap* "C-w")

;;; ---------------------------------------------------------------------------
;;; 2. Proyectos y búsqueda
;;;    (sustituye a projectile en core/bonk-project-explorer.el y a consult en
;;;    core/bonk-consult.el)
;;; ---------------------------------------------------------------------------

;; --- Raíz de proyecto -------------------------------------------------------
;; Como en projectile: primero el .git más cercano hacia arriba; si no hay,
;; el Cargo.toml más alto (la raíz del workspace); si no, lo que diga Lem.
;; Los comandos de Lem (C-x p ..., legit) usan su propia búsqueda, `find-root',
;; que se queda en el primer directorio con un marcador.
(defun bonk/ancestors (directory)
  "DIRECTORY y sus padres, del más cercano al más lejano, sin pasar de HOME."
  (loop :with home := (user-homedir-pathname)
        :for dir := (uiop:ensure-directory-pathname directory)
          :then (uiop:pathname-parent-directory-pathname dir)
        :collect dir
        :until (or (uiop:pathname-equal dir home)
                   (uiop:pathname-equal
                    dir (uiop:pathname-parent-directory-pathname dir)))))

(defun bonk/has-entry-p (directory name)
  "¿Hay en DIRECTORY un archivo o directorio llamado NAME?"
  (or (uiop:file-exists-p (merge-pathnames name directory))
      (uiop:directory-exists-p
       (merge-pathnames (uiop:ensure-directory-pathname name) directory))))

(defun bonk/project-root (&optional (directory (buffer-directory)))
  "La raíz del proyecto de DIRECTORY (por defecto, el del buffer actual)."
  (let ((ancestors (bonk/ancestors directory)))
    (or (find-if (lambda (dir) (bonk/has-entry-p dir ".git")) ancestors)
        (find-if (lambda (dir) (bonk/has-entry-p dir "Cargo.toml")) ancestors
                 :from-end t)
        (lem-core/commands/project:find-root directory))))

;; Lem da por raíz cualquier directorio con un Makefile, un TAGS o un .ignore.
;; Dentro de un repo eso deja a legit sin encontrar el .git (busca en la raíz
;; que le da `find-root'), así que se quitan de la lista.
(setf lem-core/commands/project:*root-files*
      (set-difference lem-core/commands/project:*root-files*
                      '("Makefile" "TAGS" ".ignore")
                      :test #'string=))

;; --- Lista de proyectos -----------------------------------------------------
;; projectile descubre los proyectos solo; Lem solo conoce los que se guardan
;; a mano con `project-save'.  Aquí se guarda la raíz de cada archivo que se
;; abre, y `C-c p p' elige entre ellas.
(defun bonk/remember-project (buffer)
  "Apunta el proyecto de BUFFER en la lista de proyectos de Lem."
  (ignore-errors
   (let ((root (bonk/project-root (buffer-directory buffer))))
     (when (and root
                (or (bonk/has-entry-p root ".git")
                    (bonk/has-entry-p root "Cargo.toml")))
       (let ((history (lem-core/commands/project::history)))
         (when (lem/common/history:add-history history (namestring root)
                                               :allow-duplicates nil)
           (lem/common/history:save-file history)))))))

(add-hook *find-file-hook* 'bonk/remember-project)

(define-command bonk-project-switch () ()
  "Elige un proyecto y abre su raíz (projectile-switch-project + dired)."
  ;; La lista guarda las rutas en la sintaxis de Lisp (las barras invertidas
  ;; de un nombre de directorio van duplicadas): `pathname' las interpreta.
  (find-file (pathname (lem-core/commands/project::prompt-for-project))))

(define-command bonk-project-find-file () ()
  "Abre un archivo del proyecto con búsqueda difusa (projectile-find-file)."
  (let ((root (bonk/project-root)))
    (uiop:with-current-directory (root)
      (let ((file (lem-core/commands/file:prompt-for-files-recursively)))
        (when file
          (find-file (merge-pathnames file root)))))))

(define-command bonk-project-dired () ()
  "Abre la raíz del proyecto en el gestor de archivos (projectile-dired)."
  (find-file (bonk/project-root)))

;; --- Grep -------------------------------------------------------------------
;; Lem usa `git grep' por defecto; se cambia a ripgrep.  El resultado sale en
;; una lista con vista previa; Return salta al sitio.
(lem/grep:change-grep-command "rg" :args "-nH --no-heading --color never")

(define-command bonk-project-ripgrep (pattern) ((:string "rg en el proyecto: "))
  "ripgrep en la raíz del proyecto (consult-ripgrep / projectile-ripgrep)."
  (lem/grep:grep (format nil "rg -nH --no-heading --color never -S -e ~A"
                         (uiop:escape-sh-token pattern))
                 (bonk/project-root)))

(define-command bonk-search-line (pattern) ((:string "Línea: "))
  "Lista las líneas del buffer que casan con PATTERN (consult-line).
PATTERN es una expresión regular; sin mayúsculas no distingue mayúsculas."
  (let* ((buffer (current-buffer))
         (scanner (ppcre:create-scanner
                   pattern :case-insensitive-mode (string= pattern
                                                           (string-downcase pattern))))
         (found nil))
    (lem/peek-source:with-collecting-sources (collector)
      (with-point ((p (buffer-start-point buffer)))
        (loop :for line-number :from 1
              :do (let ((line (line-string p))
                        (n line-number))
                    (when (ppcre:scan scanner line)
                      (setf found t)
                      (lem/peek-source:with-appending-source
                          (point :move-function
                                 (lambda ()
                                   (move-to-line (buffer-point buffer) n)))
                        (insert-string point (format nil "~4D" n)
                                       :attribute 'lem/peek-source:position-attribute)
                        (insert-string point ": ")
                        (insert-string point line))))
              :while (line-offset p 1))))
    (unless found
      (message "Sin resultados: ~A" pattern))))

;; --- Compilar con salto al error ---------------------------------------------
;; Lem no trae un `M-x compile'.  Este corre el comando en la raíz del
;; proyecto sin bloquear el editor y enseña la salida en la misma lista que el
;; grep: las líneas con archivo:línea (gcc, clang, rustc) saltan al error con
;; Return, y la vista previa de la derecha va siguiendo al cursor.
(defvar *bonk-compile-commands* (make-hash-table :test 'equal)
  "Último comando de compilación de cada raíz de proyecto.")

(defvar *bonk-compile-last* nil
  "Lista (comando raíz salida estado) de la última compilación.")

(defun bonk/default-compile-command (root)
  (or (gethash (namestring root) *bonk-compile-commands*)
      (cond ((bonk/has-entry-p root "Cargo.toml") "cargo build")
            ((bonk/has-entry-p root "Makefile") "make -k")
            (t "make -k"))))

(defun bonk/parse-error-location (line)
  "Si LINE señala un sitio del código devuelve (archivo número-de-línea)."
  (ppcre:register-groups-bind (file line-number)
      ("^(?:\\s*-->\\s+)?([^\\s:][^:]*):(\\d+)(?::|$)" line)
    (list file (parse-integer line-number))))

(defun bonk/show-compilation (command root output status)
  "Enseña la salida OUTPUT de COMMAND en la lista con saltos."
  (setf *bonk-compile-last* (list command root output status))
  (lem/peek-source:with-collecting-sources (collector)
    (lem/peek-source:with-insert (point)
      (insert-string point
                     (format nil "~:[FALLÓ (~D)~;bien~*~]: ~A~%en ~A~2%"
                             (eql status 0) status command root)
                     :attribute 'lem/peek-source:filename-attribute))
    (dolist (line (uiop:split-string output :separator '(#\newline)))
      (let* ((location (bonk/parse-error-location line))
             (file (and location
                        (probe-file (merge-pathnames (first location) root)))))
        (if file
            ;; La lista de Lem solo salta a la línea, no a la columna.
            (let ((line-number (second location)))
              (lem/peek-source:with-appending-source
                  (point :move-function
                         (lambda ()
                           (move-to-line (buffer-point (find-file-buffer file))
                                         line-number)))
                (insert-string point line
                               :attribute 'lem/peek-source:position-attribute)))
            (lem/peek-source:with-insert (point)
              (insert-string point line)
              (insert-character point #\newline)))))))

(defun bonk/run-compilation (command root)
  "Corre COMMAND en ROOT en otro hilo y enseña la salida al acabar."
  (setf (gethash (namestring root) *bonk-compile-commands*) command)
  (message "Compilando: ~A ..." command)
  (bt2:make-thread
   (lambda ()
     (multiple-value-bind (output error-output status)
         (uiop:run-program command
                           :directory root
                           :output :string
                           :error-output :output
                           :ignore-error-status t)
       (declare (ignore error-output))
       (send-event (lambda ()
                     (bonk/show-compilation command root output status)
                     (redraw-display)))))
   :name "bonk-compile"))

(define-command bonk-compile () ()
  "Pide un comando y compila en la raíz del proyecto (projectile-compile-project)."
  (let* ((root (bonk/project-root))
         (command (prompt-for-string "Compilar: "
                                     :initial-value (bonk/default-compile-command root)
                                     :history-symbol 'bonk-compile)))
    (bonk/run-compilation command root)))

(define-command bonk-compile-errors () ()
  "Vuelve a enseñar la salida de la última compilación (consult-compile-error)."
  (if *bonk-compile-last*
      (apply #'bonk/show-compilation *bonk-compile-last*)
      (message "Todavía no se ha compilado nada")))

;; En la lista de resultados (grep, compilación, referencias): j/k mueven
;; línea a línea; C-j / C-k y M-n / M-p saltan al resultado siguiente o
;; anterior (next-error / previous-error).  Return salta, q o Escape cierran.
(define-key lem/peek-source:*peek-source-keymap* "C-j" 'lem/peek-source:peek-source-next)
(define-key lem/peek-source:*peek-source-keymap* "C-k" 'lem/peek-source:peek-source-previous)
(define-key lem/peek-source:*peek-source-keymap* "M-n" 'lem/peek-source:peek-source-next)
(define-key lem/peek-source:*peek-source-keymap* "M-p" 'lem/peek-source:peek-source-previous)

;; --- Teclas -----------------------------------------------------------------
;; C-c p: el mapa de projectile, con ayuda de teclas.  `x v' es
;; projectile-run-vterm; `bonk-project-terminal' está en la sección 5.
(lem/transient:define-transient *bonk-project-keymap*
  :description "proyecto"
  (:key "p" :suffix 'bonk-project-switch :description "cambiar de proyecto")
  (:key "f" :suffix 'bonk-project-find-file :description "abrir archivo")
  (:key "D" :suffix 'bonk-project-dired :description "directorio raíz")
  (:key "s r" :suffix 'bonk-project-ripgrep :description "ripgrep")
  (:key "s g" :suffix 'lem/grep:project-grep :description "grep (comando entero)")
  (:key "c" :suffix 'bonk-compile :description "compilar")
  (:key "x v" :suffix 'bonk-project-terminal :description "terminal en la raíz")
  (:key "k" :suffix 'lem-core/commands/project:project-kill-buffers
   :description "matar buffers del proyecto"))

(define-key *global-keymap* "C-c p" *bonk-project-keymap*)

;; M-s: las búsquedas de consult.  (C-x b ya es `select-buffer' en Lem.)
(define-key *global-keymap* "M-s r" 'bonk-project-ripgrep)
(define-key *global-keymap* "M-s l" 'bonk-search-line)
(define-key *global-keymap* "M-s d" 'lem-core/commands/file:find-file-recursively)
(define-key *global-keymap* "M-s g" 'lem/grep:grep)

;; M-g: en Lem era `goto-line' directo; pasa a ser prefijo como en Emacs.
;; `M-g i' y `M-g f' (símbolos y diagnósticos) están en la sección 6.
(define-key *global-keymap* "M-g g" 'goto-line)
(define-key *global-keymap* "M-g M-g" 'goto-line)
(define-key *global-keymap* "M-g e" 'bonk-compile-errors)
(bonk/show-keys *global-keymap* "M-g")
(bonk/show-keys *global-keymap* "M-s")

;;; ---------------------------------------------------------------------------
;;; 3. Git: legit  (sustituye a magit, bonk-magit.el)
;;; ---------------------------------------------------------------------------
;; Se abre con C-x g, como magit-status.  Legit ya trae: s/u (stage y unstage
;; de archivo, y de hunk dentro del diff), P p (push), F p (pull), b b / b c
;; (ramas), l l (log), z z / z p (stash), r i / r a / r c / r s (rebase), g
;; (refrescar), q (salir), ? (ayuda).  Aquí se arregla lo que choca con vi y
;; se añaden amend y fetch.

;; j/k se mueven por la lista.  OJO: en legit `k' era DESCARTAR los cambios
;; del archivo; pasa a `x', como en magit con evil.
(define-key lem/legit:*peek-legit-keymap* "j" 'lem/legit:peek-legit-next)
(define-key lem/legit:*peek-legit-keymap* "k" 'lem/legit:peek-legit-previous)
(define-key lem/legit:*peek-legit-keymap* "x" 'lem/legit:peek-legit-discard-file)

(defun bonk/git (message &rest arguments)
  "Corre git con ARGUMENTS en la raíz del repo y refresca el status.
Si sale bien enseña MESSAGE; si falla, la salida de error en un popup."
  (lem/legit::with-current-project (vcs)
    (declare (ignorable vcs))
    (lem/legit:run-function (lambda () (lem/porcelain/git::run-git arguments))
                            :message message)
    (when (lem/legit::legit-status-active-p)
      (lem/legit::show-legit-status))))

;; --- Commit: c c (commit), c a (amend), c e (extend), como en magit ----------
;; En legit `c' abría el commit directamente; pasa a ser prefijo.
(define-command bonk-legit-commit () ()
  "Abre el buffer del mensaje de commit (magit: c c).  C-c C-c confirma."
  (lem/legit::legit-commit)
  (setf (buffer-value (current-buffer) 'bonk-amend) nil))

(define-command bonk-legit-amend () ()
  "Como `bonk-legit-commit' pero rehace el último commit (magit: c a).
El buffer arranca con el mensaje anterior para poder cambiarlo."
  (let ((previous (lem/legit::with-current-project (vcs)
                    (declare (ignorable vcs))
                    (lem/porcelain/git::run-git '("log" "-1" "--format=%B")))))
    (lem/legit::legit-commit)
    (let ((buffer (current-buffer)))
      (setf (buffer-value buffer 'bonk-amend) t)
      (when (stringp previous)
        (insert-string (buffer-start-point buffer)
                       (string-right-trim '(#\newline #\space) previous))
        (buffer-start (buffer-point buffer))))))

(define-command bonk-legit-extend () ()
  "Mete lo que está en stage en el último commit, sin tocar el mensaje (magit: c e)."
  (bonk/git "Commit extendido" "commit" "--amend" "--no-edit"))

(define-command bonk-legit-commit-continue () ()
  "Confirma el mensaje: commit normal, o amend si el buffer viene de `c a'."
  (if (buffer-value (current-buffer) 'bonk-amend)
      (let ((text (lem/legit::clean-commit-message (buffer-text (current-buffer)))))
        (if (str:blankp text)
            (message "Mensaje vacío: no hago nada.")
            (let ((buffer (current-buffer)))
              (lem/legit::with-current-project (vcs)
                (declare (ignorable vcs))
                (lem/legit:run-function
                 (lambda () (lem/porcelain/git::run-git
                             (list "commit" "--amend" "-m" text)))
                 :message "Commit rehecho")
                (kill-buffer buffer)
                (lem-core/commands/window:previous-window)
                (lem/legit::show-legit-status)))))
      (lem/legit::commit-continue)))

(define-key lem/legit::*legit-commit-mode-keymap* "C-c C-c" 'bonk-legit-commit-continue)

;; --- Fetch: f p (del remoto de la rama), f a (todos), como en magit ----------
(define-command bonk-legit-fetch () ()
  "git fetch."
  (bonk/git "Fetch hecho" "fetch"))

(define-command bonk-legit-fetch-all () ()
  "git fetch --all --prune."
  (bonk/git "Fetch de todos los remotos hecho" "fetch" "--all" "--prune"))

(dolist (keymap (list lem/legit:*peek-legit-keymap*
                      lem/legit::*legit-diff-mode-keymap*))
  (define-key keymap "c c" 'bonk-legit-commit)
  (define-key keymap "c a" 'bonk-legit-amend)
  (define-key keymap "c e" 'bonk-legit-extend)
  (define-key keymap "f p" 'bonk-legit-fetch)
  (define-key keymap "f a" 'bonk-legit-fetch-all))

;; --- El diff de la derecha, con vi-mode --------------------------------------
;; El diff es un modo mayor y vi-mode pone sus teclas de estado normal por
;; delante: s, u, n, p, c... no llegaban a legit.  Con este método las teclas
;; del diff ganan en ese buffer (s/u hunk, n/p hunk siguiente y anterior,
;; Return ir al código, Tab volver a la lista, q salir).  h/j/k y el resto de
;; movimientos de vi siguen igual.
(defmethod lem-vi-mode/core:mode-specific-keymaps ((mode lem/legit::legit-diff-mode))
  (list lem/legit::*legit-diff-mode-keymap*))

;; --- Rebase interactivo: el script de legit --------------------------------------
;; Legit guarda dentro del binario un script de shell que hace de "editor" de
;; git durante el rebase.  En este binario quedó vacío (se compiló antes de
;; saber qué frontend era), así que el rebase terminaba solo, sin dejar
;; editar nada.  Se recupera del código de Lem.
(when (zerop (length lem/porcelain/git::*rebase-script-content*))
  (let ((source (ignore-errors
                 (probe-file (asdf:system-relative-pathname
                              "lem-legit" "scripts/dumbrebaseeditor.sh"))))
        (written (merge-pathnames "legit/dumbrebaseeditor.sh" (lem-home))))
    (cond (source
           (setf lem/porcelain/git::*rebase-script-content*
                 (uiop:read-file-string source))
           ;; Si ya se había escrito la copia vacía, fuera: legit la reescribe.
           (when (and (probe-file written)
                      (zerop (length (uiop:read-file-string written))))
             (delete-file written)))
          (t
           (bonk/init-warning "no encuentro el script de rebase de legit; `r i' no funcionará")))))

;; --- Rebase interactivo: que git use el editor de legit ------------------------
;; Legit arranca `git rebase -i' con EDITOR apuntando a un script suyo que se
;; queda esperando mientras se edita la lista en Lem.  Pero git mira antes
;; VISUAL (yo tengo VISUAL=nvim), GIT_EDITOR y core.editor, así que lanzaba
;; nvim sin terminal y `r i' fallaba con "end of file".  GIT_SEQUENCE_EDITOR
;; manda sobre todos y solo se usa para la lista del rebase; se pone solo
;; mientras arranca el rebase, para no cambiarlo en las terminales.
(defmethod lem/porcelain:rebase-interactively :around
    ((vcs lem/porcelain/git::vcs-git) &key from)
  (declare (ignorable from))
  (let ((previous (uiop:getenv "GIT_SEQUENCE_EDITOR")))
    (setf (uiop:getenv "GIT_SEQUENCE_EDITOR")
          (lem/porcelain/git::rebase-script-path))
    (unwind-protect (call-next-method)
      (setf (uiop:getenv "GIT_SEQUENCE_EDITOR") (or previous "")))))

;; El buffer del rebase hereda de yaml-mode, y yaml-mode intenta arrancar un
;; servidor LSP que no tengo: salía un aviso de "yaml-language-server is not
;; installed" encima de la lista.  Se apaga el LSP de YAML (no lo uso).
(remove-hook lem-yaml-mode:*yaml-mode-hook* 'lem-lsp-mode::enable-lsp-mode)

;; --- El buffer del rebase interactivo, con vi-mode ---------------------------
;; Lo mismo: las letras que cambian la acción de la línea (como git-rebase-mode
;; de magit).  M-j / M-k mueven el commit.  C-c C-c sigue, C-c C-k aborta.
;; `reword' y `edit' se pueden marcar, pero legit avisa de que no los soporta.
(defun bonk/rebase-move-line (down)
  "Mueve la línea actual una posición abajo (DOWN) o arriba."
  (let ((p (current-point)))
    (with-point ((start p) (end p) (other p))
      (line-start start)
      (line-end end)
      (when (line-offset other (if down 1 -1))
        (let ((line (points-to-string start end)))
          (with-point ((other-start other) (other-end other))
            (line-start other-start)
            (line-end other-end)
            (let ((other-line (points-to-string other-start other-end)))
              (delete-between-points other-start other-end)
              (insert-string other-start line)
              (line-start start)
              (line-end end)
              (delete-between-points start end)
              (insert-string start other-line))))
        (line-offset p (if down 1 -1))
        (save-buffer (current-buffer))))))

(define-command bonk-rebase-move-line-down () ()
  (bonk/rebase-move-line t))

(define-command bonk-rebase-move-line-up () ()
  (bonk/rebase-move-line nil))

(defvar *bonk-rebase-keymap* (make-keymap :description "rebase"))
(define-key *bonk-rebase-keymap* "p" 'lem/legit::rebase-mark-line-pick)
(define-key *bonk-rebase-keymap* "r" 'lem/legit::rebase-mark-line-reword)
(define-key *bonk-rebase-keymap* "e" 'lem/legit::rebase-mark-line-edit)
(define-key *bonk-rebase-keymap* "s" 'lem/legit::rebase-mark-line-squash)
(define-key *bonk-rebase-keymap* "f" 'lem/legit::rebase-mark-line-fixup)
(define-key *bonk-rebase-keymap* "d" 'lem/legit::rebase-mark-line-drop)
(define-key *bonk-rebase-keymap* "x" 'lem/legit::rebase-mark-line-exec)
(define-key *bonk-rebase-keymap* "M-j" 'bonk-rebase-move-line-down)
(define-key *bonk-rebase-keymap* "M-k" 'bonk-rebase-move-line-up)

(defmethod lem-vi-mode/core:mode-specific-keymaps ((mode lem/legit::legit-rebase-mode))
  (list *bonk-rebase-keymap*))

;;; ---------------------------------------------------------------------------
;;; 4. Directorios  (sustituye a dired, dired-single, dired-ranger y ranger,
;;;    core/bonk-project-explorer.el)
;;; ---------------------------------------------------------------------------
;; directory-mode de Lem ya trae: Return abrir, ^ subir, m/u/t marcar, C copiar,
;; R mover o renombrar, D borrar, + crear directorio, g refrescar, q cerrar,
;; C-x C-q editar nombres como texto (wdired).  Crear un archivo: C-x C-f.

(defvar *bonk-dired-keymap* lem/directory-mode/mode:*directory-mode-keymap*)

;; SPC era "abrir en solo lectura" y tapaba al líder: se quita.
(undefine-key *bonk-dired-keymap* "Space")

;; h sube, l entra o abre (dired-single-up-directory / dired-single-buffer).
(define-key *bonk-dired-keymap* "h" 'lem/directory-mode/commands:directory-mode-up-directory)
(define-key *bonk-dired-keymap* "l" 'lem/directory-mode/commands:directory-mode-find-file)

;; --- H: mostrar u ocultar los archivos ocultos (dired-omit-mode) -------------
;; directory-mode no sabe filtrar.  Se envuelve la función interna que pinta
;; cada línea para que se salte los nombres que empiezan por punto.  Es el
;; único truco de este archivo que depende de un detalle interno de SBCL y de
;; Lem: si al actualizar deja de ir, H no hará nada, pero no rompe lo demás.
(defvar *bonk-dired-show-hidden* t
  "Si es NIL, directory-mode no enseña los archivos que empiezan por punto.
Por defecto se ven siempre; H los oculta y los vuelve a enseñar.")

(defun bonk/hidden-item-p (item)
  (let* ((pathname (lem/directory-mode/internal::item-pathname item))
         (name (if (uiop:directory-pathname-p pathname)
                   (car (last (pathname-directory pathname)))
                   (file-namestring pathname))))
    (and (null (lem/directory-mode/internal::item-content item)) ; no es ".."
         (stringp name)
         (plusp (length name))
         (char= (char name 0) #\.))))

#+sbcl
(sb-int:encapsulate
 'lem/directory-mode/internal::insert-pathname 'bonk-hide-dotfiles
 (lambda (function point item)
   (unless (and (not *bonk-dired-show-hidden*)
                (bonk/hidden-item-p item))
     (funcall function point item))))

(define-command bonk-dired-toggle-hidden () ()
  "Muestra u oculta los archivos ocultos en todos los buffers de directorio."
  (setf *bonk-dired-show-hidden* (not *bonk-dired-show-hidden*))
  (lem/directory-mode/internal:update-all-buffers)
  (message "Archivos ocultos: ~:[no~;sí~]" *bonk-dired-show-hidden*))

(define-key *bonk-dired-keymap* "H" 'bonk-dired-toggle-hidden)

;; --- y / X / p: copiar, mover y pegar (dired-ranger) -------------------------
;; y o X apuntan los archivos marcados (o el de la línea); p los copia o mueve
;; al directorio que se esté viendo.
(defvar *bonk-dired-clipboard* nil
  "Lista (OPERACIÓN . ARCHIVOS); OPERACIÓN es :copy o :move.")

(defun bonk/dired-grab (operation)
  (let ((files (lem/directory-mode/internal:selected-files (current-point))))
    (unless files
      (editor-error "No hay ningún archivo en esta línea"))
    (setf *bonk-dired-clipboard* (cons operation files))
    (message "~D archivo~:P para ~:[mover~;copiar~]: pega con p"
             (length files) (eq operation :copy))))

(define-command bonk-dired-copy () ()
  "Apunta los archivos seleccionados para copiarlos (dired-ranger-copy)."
  (bonk/dired-grab :copy))

(define-command bonk-dired-move () ()
  "Apunta los archivos seleccionados para moverlos (dired-ranger-move)."
  (bonk/dired-grab :move))

(define-command bonk-dired-paste () ()
  "Copia o mueve aquí los archivos apuntados (dired-ranger-paste)."
  (destructuring-bind (&optional operation &rest files) *bonk-dired-clipboard*
    (unless files
      (editor-error "No hay nada apuntado: usa y (copiar) o X (mover) antes"))
    (let ((destination (uiop:native-namestring (buffer-directory))))
      (dolist (file files)
        (uiop:run-program
         (append (if (eq operation :copy) '("cp" "-r" "-n" "--") '("mv" "-n" "--"))
                 (list (string-right-trim "/" (uiop:native-namestring file))
                       destination))))
      (when (eq operation :move)
        (setf *bonk-dired-clipboard* nil))
      (lem/directory-mode/internal:update-all-buffers)
      (message "~:[Movido~;Copiado~] aquí: ~D archivo~:P"
               (eq operation :copy) (length files)))))

(define-key *bonk-dired-keymap* "y" 'bonk-dired-copy)
(define-key *bonk-dired-keymap* "X" 'bonk-dired-move)
(define-key *bonk-dired-keymap* "p" 'bonk-dired-paste)

;; --- D: borrar manda a la papelera (delete-by-moving-to-trash) ---------------
;; El D de Lem borra de verdad.  Este usa `gio trash'; si no hay gio, se queda
;; el de Lem.
(define-command bonk-dired-trash () ()
  "Manda a la papelera los archivos marcados o el de la línea."
  (let ((files (lem/directory-mode/internal:selected-files (current-point))))
    (when (and files
               (prompt-for-y-or-n-p
                (format nil "¿A la papelera?~%~{- ~A~%~}"
                        (mapcar #'uiop:native-namestring files))))
      (unwind-protect
           (dolist (file files)
             (multiple-value-bind (output error-output status)
                 (uiop:run-program
                  (list "gio" "trash" "--"
                        (string-right-trim "/" (uiop:native-namestring file)))
                  :output :string :error-output :string :ignore-error-status t)
               (declare (ignore output))
               ;; gio no manda a la papelera en algunos sitios (/tmp, por ejemplo).
               (unless (eql status 0)
                 (editor-error "gio trash: ~A"
                               (string-right-trim '(#\newline) error-output)))))
        (lem/directory-mode/internal:update-all-buffers)))))

(when (exist-program-p "gio")
  (define-key *bonk-dired-keymap* "D" 'bonk-dired-trash))

;; --- SPC d ...: directorios fijos (bonk/dired-link) --------------------------
(define-command bonk-dired-here () ()
  "Abre el directorio del buffer actual (SPC d d)."
  (find-file (buffer-directory)))

(defmacro bonk/define-dired-link (key name path description)
  "Define el comando NAME, que abre PATH (relativo a HOME), y lo ata a SPC d KEY."
  `(progn
     (define-command ,name () ()
       ,(format nil "Abre ~~/~A." path)
       (find-file (merge-pathnames ,path (user-homedir-pathname))))
     (bonk/leader "directorios" ,(format nil "d ~A" key) ',name ,description)))

(bonk/leader "directorios" "d d" 'bonk-dired-here "aquí")
(bonk/define-dired-link "h" bonk-dired-home "" "home")
(bonk/define-dired-link "n" bonk-dired-notes "Notes/" "Notes")
(bonk/define-dired-link "w" bonk-dired-working "working/" "working")
(bonk/define-dired-link "p" bonk-dired-protos "Protos_and_scripts/" "Protos")
(bonk/define-dired-link "g" bonk-dired-github "github/" "github")
(bonk/define-dired-link "o" bonk-dired-downloads "Downloads/" "Downloads")
(bonk/define-dired-link "v" bonk-dired-videos "Videos/" "Videos")
(bonk/define-dired-link "." bonk-dired-config ".config/" ".config")
(bonk/define-dired-link "l" bonk-dired-local ".local/" ".local")
(bonk/define-dired-link "e" bonk-dired-emacs ".emacs.d/" ".emacs.d")

;; --- Mis extensiones, desde GitHub ------------------------------------------
;; bonk-ranger y ai-mode viven en sus propios repos (github.com/sl33pii).
;; Se clonan en ~/.local/share/lem/extensions/ la primera vez que hacen falta
;; y se cargan de ahí.  M-x bonk-update-extensions les hace git pull (hay que
;; reiniciar Lem para que se vean los cambios).
(defvar *bonk-extensions-directory*
  (merge-pathnames ".local/share/lem/extensions/" (user-homedir-pathname))
  "Donde se clonan mis extensiones de GitHub.")

(defvar *bonk-github-extensions*
  '(("bonk-ranger" . "bonk-preview.lisp")
    ("ai-mode" . "bonk-ai.lisp")
    ("lem-attach" . "load.lisp"))
  "Repos de github.com/sl33pii y el archivo que se carga de cada uno.")

(defun bonk/extension-directory (repo)
  (merge-pathnames (format nil "~A/" repo) *bonk-extensions-directory*))

(defun bonk/load-github-extension (repo)
  "Carga la extensión REPO de `*bonk-github-extensions*'; si no está clonada,
la clona antes.  Devuelve NIL (con un mensaje) si algo falla."
  (let* ((file (cdr (assoc repo *bonk-github-extensions* :test #'string=)))
         (directory (bonk/extension-directory repo))
         (path (merge-pathnames file directory)))
    (handler-case
        (progn
          (unless (probe-file path)
            (ensure-directories-exist *bonk-extensions-directory*)
            (uiop:run-program
             (list "git" "clone" "--depth" "1"
                   (format nil "https://github.com/sl33pii/~A.git" repo)
                   (uiop:native-namestring (uiop:ensure-directory-pathname directory)))
             :error-output :string))
          (load path))
      (error (condition)
        (message "~A (~A) no se pudo cargar: ~A" repo file condition)
        nil))))

(define-command bonk-update-extensions () ()
  "git pull en cada extensión de `*bonk-github-extensions*'."
  (let ((results
          (loop :for (repo) :in *bonk-github-extensions*
                :collect (format nil "~A: ~A" repo
                                 (handler-case
                                     (progn
                                       (uiop:run-program
                                        (list "git" "-C"
                                              (uiop:native-namestring (bonk/extension-directory repo))
                                              "pull" "--ff-only" "-q")
                                        :error-output :string)
                                       "al día")
                                   (error () "falló el pull"))))))
    (message "~{~A~^, ~} (reinicia Lem para cargar los cambios)" results)))

;; --- SPC r: directorio con vista previa (ranger) ----------------------------
;; Lem no trae vista de columnas con vista previa.  La mía es bonk-ranger
;; (bonk-preview.lisp): SPC r abre el directorio con la columna de vista
;; previa, i la enciende o la apaga, J y K la mueven.
;; Para apagarlo todo, poner NIL en esta variable: SPC r vuelve a ser SPC d d.
(defvar *bonk-preview-enabled* t)

(defvar *bonk-preview-loaded*
  (and *bonk-preview-enabled*
       (bonk/load-github-extension "bonk-ranger"))
  "No es NIL si la vista previa de directorios está cargada.")

(if *bonk-preview-loaded*
    (bonk/leader "directorios" "r" 'bonk-ranger "directorio con vista previa (ranger)")
    (bonk/leader "directorios" "r" 'bonk-dired-here "directorio actual"))

;;; ---------------------------------------------------------------------------
;;; 5. Terminal  (sustituye a vterm y multi-vterm, core/bonk-shell.el)
;;; ---------------------------------------------------------------------------
;; La terminal de Lem es de verdad (libvterm, como vterm): corre $SHELL (zsh)
;; y programas de pantalla completa.  Todo lo que se teclea va a la shell,
;; salvo los comandos de `*bypass-commands*'.  Necesita terminal.so (sección 0).

(defun bonk/terminal-buffers ()
  "Los buffers de terminal vivos, ordenados por nombre."
  (sort (remove-if-not #'lem-terminal/terminal-mode::buffer-terminal (buffer-list))
        #'string< :key #'buffer-name))

(defun bonk/open-terminal (directory)
  "Abre una terminal nueva con la shell en DIRECTORY."
  ;; Lem arranca la shell con `cd DIRECTORY; $SHELL' sin comillas, y eso falla
  ;; con rutas con espacios o barras invertidas: se le pasa ya entrecomillada.
  (lem-terminal/terminal-mode::create-terminal
   (uiop:escape-sh-token (uiop:native-namestring directory)))
  (message "Terminal: C-g entra en copy mode (moverse, v selecciona, y copia)"))

(define-command bonk-terminal-new () ()
  "Abre una terminal nueva en el directorio del buffer (multi-vterm, SPC V b)."
  (bonk/open-terminal (buffer-directory)))

(define-command bonk-project-terminal () ()
  "Abre una terminal nueva en la raíz del proyecto (projectile-run-vterm)."
  (bonk/open-terminal (bonk/project-root)))

(defun bonk/terminal-cycle (step)
  (let* ((terminals (bonk/terminal-buffers))
         (position (position (current-buffer) terminals)))
    (cond ((null terminals)
           (bonk-terminal-new))
          (t
           (switch-to-buffer
            (nth (if position
                     (mod (+ position step) (length terminals))
                     0)
                 terminals))))))

(define-command bonk-terminal-next () ()
  "Pasa a la terminal siguiente (multi-vterm-next)."
  (bonk/terminal-cycle 1))

(define-command bonk-terminal-previous () ()
  "Pasa a la terminal anterior (multi-vterm-prev)."
  (bonk/terminal-cycle -1))

(define-command bonk-terminal-send-ctrl-c () ()
  "Manda C-c al programa de la terminal (vterm-send-C-c).
Dentro de la terminal C-c ya llega directo; esto sirve desde el copy mode."
  (let ((terminal (lem-terminal/terminal-mode::buffer-terminal (current-buffer))))
    (unless terminal
      (editor-error "Este buffer no es una terminal"))
    (lem-terminal/terminal:input-character
     terminal #\c :mod lem-terminal/ffi::vterm_mod_ctrl)))

;; En mi Emacs `SPC V n' y `SPC V p' estaban cruzados (n llamaba a prev); aquí
;; n es siguiente y p anterior.
(bonk/leader "terminal" "V b" 'bonk-terminal-new "terminal nueva")
(bonk/leader "terminal" "V n" 'bonk-terminal-next "terminal siguiente")
(bonk/leader "terminal" "V p" 'bonk-terminal-previous "terminal anterior")
(bonk/leader "terminal" "V c c" 'bonk-terminal-send-ctrl-c "mandar C-c")

;; --- Rutas con barra invertida ------------------------------------------------
;; Tras cada tecla la terminal apunta en el buffer el directorio de la shell,
;; pero se lo pasa en sintaxis del sistema y Lem lo espera en sintaxis de Lisp:
;; dentro de un directorio con barras invertidas en el nombre salía "directory does not exist" a cada
;; pulsación.  Se envuelve la función que lee el directorio para que lo
;; devuelva como Lem lo quiere (en rutas normales no cambia nada).
#+sbcl
(sb-int:encapsulate
 'lem-terminal/terminal:process-directory 'bonk-lisp-namestring
 (lambda (function terminal)
   (let ((directory (funcall function terminal)))
     (and directory
          (namestring (uiop:ensure-directory-pathname
                       (uiop:parse-native-namestring directory)))))))

;; --- Que vi-mode no estorbe --------------------------------------------------
;; 1) La terminal está siempre en estado insert (como vterm-mode-hook en mi
;;    Emacs): así SPC escribe un espacio y ninguna tecla de normal se queda
;;    esperando una segunda.  El copy mode (para moverse por la salida y
;;    copiar) está en normal.
(defun bonk/terminal-vi-state ()
  (let ((mode (buffer-major-mode (current-buffer)))
        (state (lem-vi-mode/core:buffer-state (current-buffer))))
    (flet ((ensure (name)
             (unless (and state
                          (lem-vi-mode/core:state=
                           state (lem-vi-mode/core:ensure-state name)))
               (setf (lem-vi-mode/core:buffer-state (current-buffer)) name))))
      (case mode
        (lem-terminal/terminal-mode::terminal-mode
         (ensure 'lem-vi-mode:insert))
        (lem-terminal/terminal-mode::terminal-copy-mode
         (when (and state
                    (lem-vi-mode/core:state=
                     state (lem-vi-mode/core:ensure-state 'lem-vi-mode:insert)))
           (ensure 'lem-vi-mode:normal)))))))

(add-hook *post-command-hook* 'bonk/terminal-vi-state)

;; 2) Dentro de la terminal el líder es C-SPC (ya atado en insert, sección 1).
;;    Para que sus comandos se ejecuten en vez de mandarse a la shell como
;;    texto tienen que estar en la lista de excepciones de la terminal.
(dolist (command '(lem-vi-mode/commands:vi-window-move-left
                   lem-vi-mode/commands:vi-window-move-down
                   lem-vi-mode/commands:vi-window-move-up
                   lem-vi-mode/commands:vi-window-move-right
                   lem-vi-mode/commands:vi-window-split-horizontally
                   lem-vi-mode/commands:vi-window-split-vertically
                   lem-vi-mode/commands:vi-close
                   bonk-window-far-left
                   bonk-window-far-right
                   bonk-kill-this-buffer
                   bonk-terminal-new
                   bonk-terminal-next
                   bonk-terminal-previous
                   bonk-terminal-send-ctrl-c
                   bonk-project-terminal
                   bonk-dired-here))
  (pushnew command lem-terminal/terminal-mode::*bypass-commands*))

;; 3) C-g en la terminal entra en copy mode: es el "volver a normal" de la
;;    terminal (moverse con hjkl, seleccionar con v, copiar con y).  Para
;;    volver a escribir: i, a o Escape.  (C-x [ también entra, como en Lem.)
;;    Escape no puede entrar: tiene que llegar a los programas de la terminal.
(define-command bonk-terminal-copy-mode () ()
  "Entra en el copy mode de la terminal: su \"estado normal\" de vi, para
moverse por la salida, seleccionar (v, V) y copiar (y)."
  (unless (lem-terminal/terminal-mode::buffer-terminal (current-buffer))
    (editor-error "Este buffer no es una terminal"))
  (unless (eq (buffer-major-mode (current-buffer))
              'lem-terminal/terminal-mode::terminal-copy-mode)
    (lem-terminal/terminal-mode::terminal-copy-mode-on))
  (message "Copy mode: hjkl mueve, v/V selecciona, y copia; i, a o Esc vuelven a la shell"))

(pushnew 'bonk-terminal-copy-mode lem-terminal/terminal-mode::*bypass-commands*)

(defvar *bonk-terminal-keymap* (make-keymap :description "terminal"))
(define-key *bonk-terminal-keymap* "C-g" 'bonk-terminal-copy-mode)
;; Lo mismo desde el líder (C-SPC V v), que se ve en el menú de teclas.
(bonk/leader "terminal" "V v" 'bonk-terminal-copy-mode "copy mode (visual)")

(defmethod lem-vi-mode/core:mode-specific-keymaps
    ((mode lem-terminal/terminal-mode::terminal-mode))
  (list *bonk-terminal-keymap*))

(defvar *bonk-terminal-copy-keymap* (make-keymap :description "terminal (copy)"))
(define-key *bonk-terminal-copy-keymap* "i" 'lem-terminal/terminal-mode::terminal-copy-mode-off)
(define-key *bonk-terminal-copy-keymap* "a" 'lem-terminal/terminal-mode::terminal-copy-mode-off)
(define-key *bonk-terminal-copy-keymap* "Escape" 'lem-terminal/terminal-mode::terminal-copy-mode-off)

(defmethod lem-vi-mode/core:mode-specific-keymaps
    ((mode lem-terminal/terminal-mode::terminal-copy-mode))
  (list *bonk-terminal-copy-keymap*))

;; --- SPC a: panel de IA (ai-mode) --------------------------------------------
;; Una pantalla como la de htop o lazydocker con todas mis sesiones de IA: las
;; de Claude Code (interactivas y en segundo plano) y los chats con modelos
;; locales.  El estado de cada una (la que espera mi respuesta sale en rojo), lo
;; último de la elegida al lado, y una tecla por acción.  Es ai-mode
;; (bonk-ai.lisp), desde GitHub como bonk-ranger (sección 4); antes se llamaba
;; claude-mode.  Va en esta sección porque para entrar en una sesión de Claude
;; usa la terminal.  Si no se puede cargar, SPC a, SPC m y SPC M no hacen nada.
;;
;; Modelos locales: los .gguf de `*bonk-ai-model-path*' (o de la variable de
;; entorno LEM_AI_MODEL_PATH).  Al lanzar una sesión con uno (n en el panel,
;; Enter en la vista de modelos, SPC m) se arranca su servidor; cuando ya no
;; queda ninguna sesión activa con ese modelo, se para.  Una sesión inactiva
;; (idle) sigue contando como activa: solo cuenta como terminada al pararla
;; (x en el panel, C-c C-q en el chat) o al cerrar su buffer.  Un modelo a la
;; vez: Qwen4 y Qwen3.5-4B comparten la GPU.
(defvar *bonk-ai-loaded*
  (bonk/load-github-extension "ai-mode")
  "No es NIL si el panel de IA está cargado.")

(when *bonk-ai-loaded*
  (unless (uiop:getenv "LEM_AI_MODEL_PATH")
    (setf *bonk-ai-model-path* (list "~/src/lamq-mac-mseries-linux-port/models/")))
  ;; Los packs de LookAtMyQuant no se sirven con llama-server a secas: cada uno
  ;; tiene su lanzador en tools/, que ya lo mete en lamq.slice.
  (setf *bonk-ai-local-models*
        (list (list :file "qwen4-3.5-10.6.index.gguf" :name "Qwen4" :id "qwen4-35b-a3b"
                    :command (list "env" "LAMQ_INDEX={file}"
                                   "~/src/lamq-mac-mseries-linux-port/tools/qwen4-server" "{port}"))
              (list :file "qwen35-4b-1.2.index.gguf" :name "Qwen3.5-4B" :id "qwen35-4b"
                    :command (list "env" "LAMQ_INDEX={file}"
                                   "~/src/lamq-mac-mseries-linux-port/tools/qwen35-server" "{port}"))))
  (setf *bonk-ai-default-local-model* "Qwen4")
  (bonk/leader "ia" "a" 'bonk-ai "panel de IA (Claude y modelos locales)")
  (bonk/leader "ia" "m" 'bonk-ai-chat "chat con el modelo local")
  (bonk/leader "ia" "M" 'bonk-ai-ask "preguntar al modelo local"))

;; --- Imágenes en la terminal: lem-attach ------------------------------------
;; C-v en una terminal pega la imagen del portapapeles (la guarda en
;; ~/.cache/lem-attach/ y pega la ruta: Claude Code la muestra como [Image #1]),
;; y un archivo soltado sobre una terminal pega su ruta en vez de abrirse.
;; M-x attach-clipboard-image hace lo mismo en cualquier buffer.
(bonk/load-github-extension "lem-attach")

;;; ---------------------------------------------------------------------------
;;; 6. C y Rust  (sustituye a lsp-mode, lsp-ui, company, flycheck y rustic,
;;;    core/bonk-ide.el)
;;; ---------------------------------------------------------------------------
;; Resaltado e indentación: los traen c-mode y rust-mode de Lem.

;; --- Servidores LSP ----------------------------------------------------------
;; Esta copia de Lem no trae configuración de LSP ni para C ni para Rust (la
;; de Rust está comentada y apunta a `rls').  Se definen aquí.  Al abrir un
;; archivo de ese modo, Lem arranca el servidor y activa lsp-mode.

;; Lem habla con el servidor por un pseudo-terminal donde stdout y stderr son
;; lo mismo.  Lo que el servidor escriba por stderr rompe el protocolo: clangd,
;; al verse en un terminal, imprime un texto de ayuda y la sesión se quedaba
;; para siempre en "initializing".  Por eso todos los servidores se lanzan con
;; `sh -c "exec ... 2>/dev/null"'; lo hace este método para cualquier spec.
(defmethod lem-lsp-mode/spec:spec-command :around ((spec lem-lsp-mode/spec::spec))
  (let ((command (call-next-method)))
    (if (and (consp command)
             (eq (lem-lsp-mode/spec:spec-connection-mode spec) :stdio)
             (not (equal (first command) "sh")))
        (list "sh" "-c"
              (format nil "exec ~{~A~^ ~} 2>/dev/null"
                      (mapcar #'uiop:escape-sh-token command)))
        command)))

;; Si el servidor de un lenguaje no está instalado, Lem saca un popup de
;; "X is not installed" cada vez que se abre un archivo.  Con esto, sin
;; servidor el archivo se abre sin LSP y solo se avisa una vez abajo.
(defvar *bonk-lsp-missing-reported* '()
  "Servidores LSP que faltan y de los que ya se avisó en esta sesión.")

(defun bonk/maybe-enable-lsp ()
  "Activa lsp-mode en el buffer si el servidor de su lenguaje está instalado."
  (let* ((spec (lem-lsp-mode/spec:get-language-spec
                (buffer-major-mode (current-buffer))))
         (command (and spec (slot-value spec 'lem-lsp-mode/spec::command)))
         (program (and (consp command) (first command))))
    (cond ((null spec))
          ((or (null program) (exist-program-p program))
           (lem-lsp-mode::enable-lsp-mode))
          ((not (member program *bonk-lsp-missing-reported* :test #'string=))
           (push program *bonk-lsp-missing-reported*)
           (message "Sin LSP en este lenguaje: no está instalado ~A" program)))))

(defun bonk/setup-language (mode)
  "Deja MODE con LSP solo si hay servidor, y con completado al teclear."
  (let ((hook (mode-hook-variable mode)))
    (when hook
      (setf (symbol-value hook)
            (remove 'lem-lsp-mode::enable-lsp-mode (symbol-value hook) :key #'car))
      (add-hook (symbol-value hook) 'bonk/maybe-enable-lsp)
      (add-hook (symbol-value hook) 'bonk/enable-auto-complete))))

;; clangd, con los mismos argumentos que lsp-clients-clangd-args.
(lem-lsp-mode:define-language-spec (bonk-c-spec lem-c-mode:c-mode)
  :language-id "c"
  :root-uri-patterns '("compile_commands.json" "compile_flags.txt" ".clangd" "Makefile")
  :command '("clangd"
             "-j=4"
             "--log=error"
             "--background-index"
             "--completion-style=detailed"
             "--pch-storage=memory"
             "--header-insertion=never"
             "--header-insertion-decorators=0")
  :readme-url "https://clangd.llvm.org/"
  :connection-mode :stdio)

;; rust-analyzer.  `check.command = clippy' hace que los diagnósticos al
;; guardar sean los de clippy (el checker rustic-clippy de flycheck).
(lem-lsp-mode:define-language-spec (bonk-rust-spec lem-rust-mode:rust-mode)
  :language-id "rust"
  :root-uri-patterns '("Cargo.toml")
  :command '("rust-analyzer")
  :readme-url "https://rust-analyzer.github.io/"
  :connection-mode :stdio)

(defmethod lem-lsp-mode:spec-initialization-options ((spec bonk-rust-spec))
  (lem-lsp-base/type:make-lsp-map
   "check" (lem-lsp-base/type:make-lsp-map "command" "clippy")))

;; --- Rutas con espacios o barras invertidas -----------------------------------
;; Lem arma la URI de un archivo pegando "file://" a la ruta, sin escapar
;; nada.  Con una ruta con espacios o barras invertidas el servidor entiende
;; otro archivo y Lem no reconoce las respuestas.  Aquí se redefinen las tres
;; funciones de Lem que convierten entre ruta y URI para que escapen (%20,
;; %5C...) y comparen bien.  Es un parche en caliente sobre funciones de Lem:
;; si una actualización las cambia, borrar este bloque y probar.
;; Con esto rust-analyzer funciona en ese árbol.  clangd no del todo: él
;; mismo convierte las barras invertidas en "/", no encuentra
;; compile_flags.txt y devuelve los diagnósticos a otra ruta.
(defun bonk/uri-encode-path (path)
  "PATH con todo lo que no sea letra, dígito o -._~/ escrito como %XX (UTF-8)."
  (with-output-to-string (out)
    (loop :for octet :across (babel:string-to-octets path :encoding :utf-8)
          :for char := (code-char octet)
          :do (if (and (< octet 128)
                       (or (alphanumericp char) (find char "-._~/")))
                  (write-char char out)
                  (format out "%~2,'0X" octet)))))

(defun bonk/uri-decode (uri)
  "URI sin los %XX; si no se puede decodificar, tal cual."
  (or (ignore-errors (quri:url-decode uri)) uri))

#+sbcl
(sb-ext:without-package-locks
  (defun lem-lsp-base/utils:pathname-to-uri (pathname)
    (format nil "file://~A"
            (bonk/uri-encode-path (uiop:native-namestring pathname))))

  (defun lem-lsp-base/utils:uri-to-pathname (uri)
    (let ((decoded (bonk/uri-decode uri)))
      (uiop:parse-native-namestring
       (if (alexandria:starts-with-subseq "file://" decoded)
           (subseq decoded (length "file://"))
           decoded))))

  (defun lem-lsp-mode::find-buffer-from-uri (uri)
    (let ((wanted (bonk/uri-decode uri)))
      (find-if (lambda (buffer)
                 (string= wanted (bonk/uri-decode (lem-lsp-mode::buffer-uri buffer))))
               (buffer-list)))))

;; --- Referencias --------------------------------------------------------------
;; El `find-references' de Lem manda `includeDeclaration: null' y tanto clangd
;; como rust-analyzer rechazan la petición (esperan true o false), así que no
;; salía nada.  Este comando hace la misma petición con `true'.
(define-command bonk-find-references () ()
  "Lista las referencias al símbolo bajo el cursor (xref-find-references)."
  (if (mode-active-p (current-buffer) 'lem-lsp-mode::lsp-mode)
      (lem-lsp-mode::text-document/references
       (current-point) #'lem/language-mode:display-xref-references t)
      (lem/language-mode:find-references)))

;; --- Teclas de LSP -----------------------------------------------------------
;; Las de evil: g d definición, g r referencias, K hover.  C-o vuelve atrás.
;; (M-. / M-? / M-, también funcionan, como en Emacs.)
(define-key lem-vi-mode:*normal-keymap* "g d" 'lem/language-mode:find-definitions)
(define-key lem-vi-mode:*normal-keymap* "g r" 'bonk-find-references)
(define-key lem/language-mode:*language-mode-keymap* "M-?" 'bonk-find-references)
(define-key lem-vi-mode:*normal-keymap* "K" 'lem-lsp-mode::lsp-hover)

;; C-c l: el mapa de lsp-mode (lsp-keymap-prefix), con ayuda de teclas.
(lem/transient:define-transient *bonk-lsp-keymap*
  :description "lsp"
  (:key "g g" :suffix 'lem/language-mode:find-definitions :description "definición")
  (:key "g r" :suffix 'bonk-find-references :description "referencias")
  (:key "g i" :suffix 'lem-lsp-mode::lsp-implementation :description "implementación")
  (:key "g t" :suffix 'lem-lsp-mode::lsp-type-definition :description "definición del tipo")
  (:key "h h" :suffix 'lem-lsp-mode::lsp-hover :description "hover")
  (:key "h s" :suffix 'lem-lsp-mode::lsp-signature-help :description "firma")
  (:key "r r" :suffix 'lem-lsp-mode::lsp-rename :description "renombrar")
  (:key "r o" :suffix 'lem-lsp-mode::lsp-organize-imports :description "ordenar imports")
  (:key "a a" :suffix 'lem-lsp-mode::lsp-code-action :description "code actions")
  (:key "= =" :suffix 'lem-lsp-mode::lsp-document-format :description "formatear buffer")
  (:key "= r" :suffix 'lem-lsp-mode::lsp-document-range-format :description "formatear región")
  (:key "w r" :suffix 'lem-lsp-mode::lsp-restart-server :description "reiniciar servidor"))

(define-key lem-lsp-mode::*lsp-mode-keymap* "C-c l" *bonk-lsp-keymap*)

;; M-g i símbolos del archivo (consult-imenu), M-g f diagnósticos del buffer
;; (consult-flymake).  C-c C-c l es la lista de errores de rustic.
(define-key *global-keymap* "M-g i" 'lem-lsp-mode::lsp-document-symbol)
(define-key *global-keymap* "M-g f" 'lem-lsp-mode::lsp-document-diagnostics)

;; --- Completado ---------------------------------------------------------------
;; Lem abre el popup de completado con Tab y al escribir `.' o `::'.  Para que
;; salga solo al teclear, como company (company-minimum-prefix-length 2), se
;; pide el completado en cuanto la palabra tiene dos letras.  En el popup:
;; Tab o M-n / M-p eligen, Return acepta, C-g cierra.
(defun bonk/word-length-before-point ()
  "Cuántos caracteres de identificador hay justo antes del cursor."
  (let ((line (line-string (current-point)))
        (end (point-charpos (current-point))))
    (- end
       (or (position-if-not (lambda (c) (or (alphanumericp c) (char= c #\_)))
                            line :end end :from-end t)
           -1)
       1)))

(defun bonk/auto-complete (char)
  (when (and (or (alphanumericp char) (char= char #\_))
             (mode-active-p (current-buffer) 'lem-lsp-mode::lsp-mode)
             (not (mode-active-p (current-buffer) 'lem/completion-mode:completion-mode))
             (>= (bonk/word-length-before-point) 2))
    (ignore-errors (lem/language-mode::complete-symbol))))

(defun bonk/enable-auto-complete ()
  (add-hook (variable-value 'self-insert-after-hook :buffer (current-buffer))
            'bonk/auto-complete))

(bonk/setup-language 'lem-c-mode:c-mode)
(bonk/setup-language 'lem-rust-mode:rust-mode)

;; --- Formato -----------------------------------------------------------------
;; Rust: rustfmt al guardar (rustic-format-on-save), con la edición 2021 de
;; rustic-rustfmt-config-alist.  C-c C-f formatea a mano, como en rustic.
;; C: nada al guardar, igual que hoy; a mano con C-c l = = (clangd).
;; No se usa `lem:*auto-format*' porque formatearía también C.
(setf lem-rust-mode::*rust-format-buffer* "rustfmt --edition 2021")

(defun bonk/rustfmt-on-save (buffer)
  (when (eq (buffer-major-mode buffer) 'lem-rust-mode:rust-mode)
    (format-buffer :buffer buffer :auto t)))

(add-hook (variable-value 'after-save-hook :global t) 'bonk/rustfmt-on-save)

;; --- Compilar ----------------------------------------------------------------
;; Rust: las teclas de rustic (C-c C-c C-b build, C-r run, C-t test, C-k
;; check, C-l clippy).  La salida sale en la lista con salto al error de la
;; sección 2.
(defmacro bonk/define-cargo-command (name key subcommand)
  `(progn
     (define-command ,name () ()
       ,(format nil "Corre `cargo ~A' en la raíz del proyecto." subcommand)
       (bonk/run-compilation ,(format nil "cargo ~A" subcommand) (bonk/project-root)))
     (define-key lem-rust-mode::*rust-mode-keymap* ,key ',name)))

(bonk/define-cargo-command bonk-cargo-build "C-c C-c C-b" "build")
(bonk/define-cargo-command bonk-cargo-run "C-c C-c C-r" "run")
(bonk/define-cargo-command bonk-cargo-test "C-c C-c C-t" "test")
(bonk/define-cargo-command bonk-cargo-check "C-c C-c C-k" "check")
(bonk/define-cargo-command bonk-cargo-clippy "C-c C-c C-l" "clippy")
(define-key lem-rust-mode::*rust-mode-keymap* "C-c C-c l" 'lem-lsp-mode::lsp-document-diagnostics)

;; C: C-c C-r m corre `make' con el Makefile del proyecto.  Busca el Makefile
;; más cercano hacia arriba desde el archivo, sin salir del proyecto.
(defun bonk/makefile-directory ()
  "El directorio con Makefile más cercano al buffer, dentro del proyecto."
  (let ((root (bonk/project-root)))
    (loop :for dir :in (bonk/ancestors (buffer-directory))
          :when (some (lambda (name) (uiop:file-exists-p (merge-pathnames name dir)))
                      '("Makefile" "makefile" "GNUmakefile"))
            :return dir
          :until (uiop:pathname-equal dir root))))

(define-command bonk-make () ()
  "Corre `make' donde esté el Makefile del proyecto."
  (let ((directory (bonk/makefile-directory)))
    (if directory
        (bonk/run-compilation "make" directory)
        (editor-error "No encuentro un Makefile en este proyecto"))))

(define-key lem-c-mode::*c-mode-keymap* "C-c C-r m" 'bonk-make)

;;; ---------------------------------------------------------------------------
;;; 7. Otros lenguajes, Markdown y LaTeX
;;;    (Python, ensamblador/NASM, Verilog, Ruby, JavaScript/TypeScript, Zig,
;;;    Odin; sustituye a las secciones de esos lenguajes en core/bonk-ide.el)
;;; ---------------------------------------------------------------------------
;; Resaltado e indentación los pone el modo de Lem de cada lenguaje (el de
;; Verilog no existía: está más abajo).  Todo lo de LSP de la sección 6 vale
;; igual aquí: g d, g r, K, C-c l ..., M-g f, M-g i, completado al teclear.
;; El LSP solo arranca si el servidor está instalado y en el PATH; la tabla de
;; qué servidor usa cada lenguaje y cómo instalarlo está en lem-vs-emacs.md.

;; --- Servidores que Lem no trae configurados, o que yo uso distintos ---------
;; Python: pyright, como lsp-pyright en Emacs (Lem traía pylsp).
(lem-lsp-mode:define-language-spec (bonk-python-spec lem-python-mode:python-mode)
  :language-id "python"
  :root-uri-patterns '("pyproject.toml" "setup.py" "setup.cfg" "requirements.txt"
                       "pyrightconfig.json")
  :command '("pyright-langserver" "--stdio")
  :install-command "npm install -g --prefix ~/.local pyright"
  :readme-url "https://github.com/microsoft/pyright"
  :connection-mode :stdio)

;; Ruby: ruby-lsp (en Emacs tenía solargraph desactivado).
(lem-lsp-mode:define-language-spec (bonk-ruby-spec lem-ruby-mode:ruby-mode)
  :language-id "ruby"
  :root-uri-patterns '("Gemfile" ".ruby-version")
  :command '("ruby-lsp")
  :install-command "gem install ruby-lsp"
  :readme-url "https://github.com/Shopify/ruby-lsp"
  :connection-mode :stdio)

;; Ensamblador (GAS y NASM): asm-lsp.
(lem-lsp-mode:define-language-spec (bonk-asm-spec lem-asm-mode:asm-mode)
  :language-id "asm"
  :root-uri-patterns '(".asm-lsp.toml" "Makefile")
  :command '("asm-lsp")
  :install-command "cargo install asm-lsp"
  :readme-url "https://github.com/bergercookie/asm-lsp"
  :connection-mode :stdio)

;; --- Extensiones de archivo que faltaban -------------------------------------
(define-file-type ("nasm" "S") lem-asm-mode:asm-mode)
(define-file-type ("pyi") lem-python-mode:python-mode)
(define-file-type ("rake" "gemspec" "ru" "Rakefile") lem-ruby-mode:ruby-mode)
(define-file-type ("mts" "cts") lem-typescript-mode:typescript-mode)

;; --- Verilog / SystemVerilog --------------------------------------------------
;; Lem no trae modo de Verilog (sustituye a verilog-mode).  Este es mínimo:
;; resaltado, comentarios (M-/) e indentación sencilla por begin/end.
(defparameter *bonk-verilog-keywords*
  '("module" "endmodule" "begin" "end" "always" "always_ff" "always_comb"
    "always_latch" "initial" "assign" "if" "else" "case" "casex" "casez"
    "endcase" "default" "for" "while" "repeat" "forever" "function"
    "endfunction" "task" "endtask" "generate" "endgenerate" "genvar"
    "posedge" "negedge" "or" "and" "not" "parameter" "localparam" "defparam"
    "typedef" "enum" "struct" "union" "packed" "interface" "endinterface"
    "modport" "package" "endpackage" "import" "export" "class" "endclass"
    "return" "break" "continue" "unique" "priority" "fork" "join" "wait"
    "disable" "assert" "property" "endproperty" "sequence" "endsequence"
    "program" "endprogram" "specify" "endspecify" "primitive" "endprimitive"))

(defparameter *bonk-verilog-types*
  '("input" "output" "inout" "wire" "reg" "logic" "bit" "byte" "int" "integer"
    "shortint" "longint" "real" "realtime" "time" "signed" "unsigned" "tri"
    "supply0" "supply1" "string" "void" "event" "const" "static" "automatic"
    "var" "ref"))

(defun bonk/verilog-words (words)
  (format nil "\\b(?:~{~A~^|~})\\b" words))

(defvar *bonk-verilog-syntax-table*
  (let ((table (make-syntax-table
                :space-chars '(#\space #\tab #\newline)
                :symbol-chars '(#\_ #\$)
                :paren-pairs '((#\( . #\)) (#\[ . #\]) (#\{ . #\}))
                :string-quote-chars '(#\")
                :line-comment-string "//"
                :block-comment-pairs '(("/*" . "*/")))))
    (set-syntax-parser
     table
     (make-tmlanguage
      :patterns
      (make-tm-patterns
       (make-tm-region "//" "$" :name 'syntax-comment-attribute)
       (make-tm-region '(:sequence "/*") '(:sequence "*/")
                       :name 'syntax-comment-attribute)
       (make-tm-region '(:sequence "\"") '(:sequence "\"")
                       :name 'syntax-string-attribute
                       :patterns (make-tm-patterns (make-tm-match "\\\\.")))
       ;; `define, `include, `timescale...
       (make-tm-match "`\\w+" :name 'syntax-builtin-attribute)
       ;; $display, $finish...
       (make-tm-match "\\$\\w+" :name 'syntax-function-name-attribute)
       (make-tm-match (bonk/verilog-words *bonk-verilog-keywords*)
                      :name 'syntax-keyword-attribute)
       (make-tm-match (bonk/verilog-words *bonk-verilog-types*)
                      :name 'syntax-type-attribute)
       ;; 8'hFF, 4'b1010, 32'd10, 42
       (make-tm-match "\\b\\d*'[sS]?[bBoOdDhH][0-9a-fA-F_xXzZ?]+|\\b\\d[\\d_]*\\b"
                      :name 'syntax-constant-attribute))))
    table))

(defparameter *bonk-verilog-indent* 3
  "Espacios por nivel, como verilog-indent-level de verilog-mode.")

(defun bonk/line-indentation (line)
  (- (length line) (length (string-left-trim '(#\space #\tab) line))))

(defun bonk/verilog-opens-block-p (line)
  "¿LINE abre un bloque cuyo contenido va un nivel más adentro?"
  (ppcre:scan "(?:\\bbegin\\b(?:\\s*:\\s*\\w+)?|\\($|\\b(?:module|interface|package|class|function|task|generate|fork|case[xz]?)\\b.*[;)])\\s*(?://.*)?$"
              line))

(defun bonk/verilog-calc-indent (point)
  "Sangría de la línea de POINT: la de la línea anterior con texto, un nivel
más si esa abre bloque y un nivel menos si esta lo cierra.  Tras el `);' que
cierra una lista de puertos, el cuerpo va un nivel dentro de su `module'."
  (with-point ((previous point))
    (let ((indent 0)
          (current (string-left-trim '(#\space #\tab) (line-string point))))
      (loop :while (line-offset previous -1)
            :unless (blank-line-p previous)
              :do (let ((line (line-string previous)))
                    (setf indent (bonk/line-indentation line))
                    (cond ((ppcre:scan "^\\s*\\)\\s*;" line)
                           ;; Buscar hacia arriba la línea que abrió el paréntesis.
                           (loop :while (line-offset previous -1)
                                 :do (let ((opener (line-string previous)))
                                       (when (ppcre:scan "\\(\\s*(?://.*)?$" opener)
                                         (setf indent
                                               (+ (bonk/line-indentation opener)
                                                  (if (ppcre:scan "\\b(?:module|interface|program)\\b"
                                                                  opener)
                                                      *bonk-verilog-indent*
                                                      0)))
                                         (return)))))
                          ((bonk/verilog-opens-block-p line)
                           (incf indent *bonk-verilog-indent*))))
                  (return))
      (when (ppcre:scan "^(?:end\\w*|join\\w*|\\))" current)
        (decf indent *bonk-verilog-indent*))
      (max 0 indent))))

(define-major-mode bonk-verilog-mode lem/language-mode:language-mode
    (:name "Verilog"
     :keymap *bonk-verilog-mode-keymap*
     :syntax-table *bonk-verilog-syntax-table*
     :mode-hook *bonk-verilog-mode-hook*)
  (setf (variable-value 'enable-syntax-highlight) t
        (variable-value 'indent-tabs-mode) nil
        (variable-value 'calc-indent-function) 'bonk/verilog-calc-indent
        (variable-value 'lem/language-mode:line-comment) "//"
        (variable-value 'lem/language-mode:insertion-line-comment) "// "))

(define-file-type ("v" "vh" "sv" "svh") bonk-verilog-mode)

;; LSP de Verilog: verible.
(lem-lsp-mode:define-language-spec (bonk-verilog-spec bonk-verilog-mode)
  :language-id "systemverilog"
  :root-uri-patterns '("verible.filelist" ".rules.verible_lint" "Makefile")
  :command '("verible-verilog-ls")
  :install-command "binarios en https://github.com/chipsalliance/verible/releases"
  :readme-url "https://github.com/chipsalliance/verible"
  :connection-mode :stdio)

;; --- LSP solo si hay servidor, y completado al teclear -----------------------
;; Python y los que definen spec aquí arriba; JavaScript y TypeScript usan
;; typescript-language-server, Zig usa zls y Odin usa ols (specs de Lem).
(dolist (mode '(lem-python-mode:python-mode
                lem-ruby-mode:ruby-mode
                lem-asm-mode:asm-mode
                lem-js-mode:js-mode
                lem-typescript-mode:typescript-mode
                lem-zig-mode:zig-mode
                lem-odin-mode:odin-mode
                bonk-verilog-mode))
  (bonk/setup-language mode))

;; Formato: nada al guardar en estos lenguajes, como en mi Emacs
;; (zig-format-on-save nil, prettier sin activar).  A mano: C-c l = = con el
;; servidor, o C-c C-f en Zig y Odin (zig fmt, odinfmt).

;; --- Markdown: vista previa ----------------------------------------------------
;; C-c C-c p enseña el Markdown renderizado dentro de Lem, en una ventana al
;; lado, y lo refresca mientras escribes; C-c C-c l lo abre en el navegador.
;; Está en su propio archivo, bonk-markdown.lisp (con bonk-md-render.py, el
;; proceso que renderiza para la ventana SDL2).  Ese archivo también arregla dos
;; cosas de markdown-mode que hacían imposible editar un .md grande: renderizaba
;; el documento entero en cada tecla (Lem moría sin memoria) y recoloreaba el
;; buffer entero en cada tecla.  Si no se puede cargar, las dos teclas abren el
;; navegador, como hace markdown-mode de fábrica.
(defvar *bonk-markdown-loaded*
  (and *load-truename*
       (handler-case
           (load (merge-pathnames "bonk-markdown.lisp" *load-truename*))
         (error (condition)
           (message "bonk-markdown.lisp no se pudo cargar: ~A" condition)
           nil)))
  "No es NIL si la vista previa de Markdown dentro de Lem está cargada.")

(unless *bonk-markdown-loaded*
  (define-key lem-markdown-mode::*markdown-mode-keymap* "C-c C-c p"
    'lem-markdown-mode/preview/preview::markdown-preview-external-browser)
  (define-key lem-markdown-mode::*markdown-mode-keymap* "C-c C-c l"
    'lem-markdown-mode/preview/preview::markdown-preview-external-browser))

;; --- LaTeX ---------------------------------------------------------------------
;; Lem no trae modo de LaTeX: está en bonk-latex.lisp (resaltado, sangría, LSP
;; con texlab, latexmk y zathura con SyncTeX en los dos sentidos).  En un .tex:
;; C-c C-c c compila, v enseña el PDF en la línea del cursor, w recompila al
;; guardar, k borra auxiliares.  Ctrl+clic en zathura vuelve al .tex.
;; Es opcional: con :auto solo se carga si hay LaTeX (latexmk en el PATH o un
;; TeX Live en ~/.local/texlive/); T lo carga siempre y NIL nunca.
(defvar *bonk-latex* :auto
  "Cargar bonk-latex.lisp: T, NIL o :AUTO (solo si hay LaTeX instalado).")

(defun bonk/latex-installed-p ()
  (or (exist-program-p "latexmk")
      (directory (merge-pathnames ".local/texlive/*/bin/*/latexmk"
                                  (user-homedir-pathname)))))

(when (if (eq *bonk-latex* :auto) (bonk/latex-installed-p) *bonk-latex*)
  (handler-case (load (merge-pathnames "bonk-latex.lisp" *load-truename*))
    (error (condition)
      (bonk/init-warning "bonk-latex.lisp no se pudo cargar: ~A" condition))))
