; Отрисовка титула на Z80: TitleScreen.render как проигрыватель таблиц p2c_z80_title.inc (генератор
; p2c_title_native.py — значения и порядок выводов из title.py, сверены с render на кадрах 0…4096).
; Страница банка TITLE_PAGE (#4F, область _BANK79). Порядок выводов: глифы логотипа, строки, приглашение;
; каждый вывод — p2c_blit16 (резидент). У логотипа вершины — готовые слова VERTEX2F в физических пикселях
; (title_play_vertex): буквы движутся равномерно, без округления до логической сетки 640×480. Запись кадра 0 —
; буквы за краем экрана: загрузка в RAM_G до начала движения.
; Строки: слова display list каждой строки, приглашения и «GAME STARTING» считает один раз p2c_blit16 в кадре 0
; (title_record_block), дальше они копируются (title_play_block). Прежде ~70 выводов p2c_blit16 на кадр занимали
; 315 тысяч тактов при 237 тысячах на кадр развёртки, и титул с текстом шёл с половинной частотой.
;
; void p2c_title_render_native(const int32_t *frame, const uint8_t *starting) __banked — в стеке (SP+5) адрес поля
; кадра TitleScreen, (SP+7) — адрес поля starting (старт игры запрошен: вместо приглашения — «GAME STARTING»).
        .module p2c_z80_title
        .include "p2c_z80_title_constants.inc"
        .include "p2c_z80_config.inc"
        .globl  _p2c_title_render_native
        .globl  b_p2c_title_render_native
        .globl  _p2c_blit16
        .globl  _p2c_dl_fill
        .globl  _p2c_dl_sent
        .globl  _p2c_dl_flush
        .globl  _p2c_ft_blits
        .globl  _p2c_ft_handle
        .globl  _p2c_ft_cell
        .globl  _p2c_ft_foreign

b_p2c_title_render_native = 79

        .area   _BANK79

_p2c_title_render_native::
        ld      hl, #7
        add     hl, sp
        ld      a, (hl)
        inc     hl
        ld      h, (hl)
        ld      l, a                    ; HL → поле starting
        ld      a, (hl)
        ld      (title_starting_flag), a
        ld      hl, #5
        add     hl, sp
        ld      a, (hl)
        inc     hl
        ld      h, (hl)
        ld      l, a                    ; HL → кадр (int32, не отрицательный)
        ld      e, (hl)
        inc     hl
        ld      d, (hl)                 ; DE = младшее слово кадра
        ld      a, e
        ld      (title_low), a          ; младший байт — фаза мерцания приглашения
        inc     hl
        ld      a, (hl)
        inc     hl
        or      a, (hl)
        jr      z, title_fits
        ld      de, #0xFFFF             ; кадр ≥ 65536: пороги логотипа и строк пройдены
title_fits:
        ld      (title_frame), de
        ; Слова строк записываются в кадре 0 и после чужого вывода (слоты RAM_G раздаются заново).
        ld      a, (_p2c_ft_foreign)
        or      a, a
        jr      nz, title_need_words
        ld      a, d
        or      a, e
        ld      a, #0
        jr      nz, title_words_known
title_need_words:
        ld      a, #1
title_words_known:
        ld      (title_record_flag), a

        ; --- логотип: запись min(кадр, TITLE_LOGO_LAST) ------------------------------------------------
        ld      hl, #TITLE_LOGO_LAST
        or      a, a
        sbc     hl, de
        jr      nc, title_logo_frame    ; кадр ≤ LAST
        ld      de, #TITLE_LOGO_LAST
title_logo_frame:
        ld      hl, #title_logo_index
        add     hl, de
        add     hl, de                  ; HL → адрес записи кадра
        ld      a, (hl)
        inc     hl
        ld      h, (hl)
        ld      l, a
        ld      b, (hl)                 ; B = число выводов
        inc     hl
        call    title_play_vertex
        ld      a, (title_record_flag)
        or      a, a
        jr      z, title_text
        ld      hl, #title_blocks
        ld      b, #TITLE_BLOCKS
title_record_all:
        push    bc
        push    hl
        call    title_record_block
        pop     hl
        ld      bc, #TITLE_BLOCK_SIZE
        add     hl, bc
        pop     bc
        djnz    title_record_all
title_text:

        ; --- строки: выводов counts[min((кадр − первый + 1) · 3, n)] ------------------------------------
        ld      hl, #title_lines
        ld      b, #TITLE_LINES
title_line:
        push    bc
        ld      e, (hl)
        inc     hl
        ld      d, (hl)                 ; DE = первый кадр строки
        inc     hl
        ld      c, (hl)                 ; C = n (видимых знаков строки)
        inc     hl
        ld      (title_line_ptr), hl    ; → адреса счётчиков и выводов
        ld      hl, (title_frame)
        or      a, a
        sbc     hl, de                  ; кадр − первый
        jr      c, title_line_next      ; кадр < первого: видимых знаков 0
        inc     hl                      ; шаг = кадр − первый + 1 (1…65535)
        ld      a, h
        or      a, a
        jr      z, title_step_byte
        ld      hl, #255                ; шаг ≥ 256: насыщение
title_step_byte:
        ld      de, #title_scaled
        add     hl, de
        ld      a, (hl)                 ; A = min(шаг · 3, 255)
        cp      a, c
        jr      c, title_visible
        ld      a, c                    ; не больше n
title_visible:
        ld      hl, (title_line_ptr)
        ld      e, (hl)
        inc     hl
        ld      d, (hl)                 ; DE → счётчики
        inc     hl
        push    hl
        ex      de, hl
        ld      e, a
        ld      d, #0
        add     hl, de
        ld      b, (hl)                 ; B = выводов при A видимых знаках
        pop     hl
        ld      a, (hl)
        inc     hl
        ld      h, (hl)
        ld      l, a                    ; HL → блок слов строки
        ld      a, b
        call    title_play_block
title_line_next:
        ld      hl, (title_line_ptr)
        inc     hl
        inc     hl
        inc     hl
        inc     hl                      ; следующая строка таблицы
        pop     bc
        djnz    title_line

        ; --- старт запрошен: строка «GAME STARTING» вместо приглашения ------------------------------------------
        ld      a, (title_starting_flag)
        or      a, a
        jr      z, title_prompt_check
        ld      hl, #title_starting_block
        jr      title_play_whole        ; вывод и возврат
title_prompt_check:
        ; --- приглашение: кадр ≥ FIRST и ((кадр − FIRST) & MASK) < VISIBLE --------------------------------
        ld      hl, (title_frame)
        ld      de, #TITLE_PROMPT_FIRST
        or      a, a
        sbc     hl, de
        ret     c
        ld      a, (title_low)
        sub     a, #<TITLE_PROMPT_FIRST ; (кадр − FIRST) по модулю 256
        and     a, #TITLE_PROMPT_MASK
        cp      a, #TITLE_PROMPT_VISIBLE
        ret     nc
        ld      hl, #title_prompt_block
        ; вывод блока приглашения и возврат

; Вывод блока HL целиком.
title_play_whole:
        call    title_load_block
        ld      a, (title_block_count)
        jr      title_play_loaded

; Вывод слов первых A выводов блока HL: копия готовых слов в буфер display list частями до его конца (256 байт);
; полный буфер уходит в RAM_DL (p2c_dl_flush). Портит все регистры, кроме IX.
title_play_block:
        push    af
        call    title_load_block
        pop     af
title_play_loaded:
        ld      l, a
        ld      h, #0
        add     hl, hl
        ld      de, (title_block_offsets)
        add     hl, de
        ld      c, (hl)
        inc     hl
        ld      b, (hl)                 ; BC = байт слов
        ld      hl, (title_block_words)
title_copy:
        ld      a, b
        or      a, c
        jr      z, title_copy_done
        ld      a, (_p2c_dl_fill + 1)
        or      a, a
        jr      z, title_copy_room      ; заполнено < 256
        push    hl
        push    bc
        call    _p2c_dl_flush
        pop     bc
        pop     hl
title_copy_room:
        push    hl
        ld      hl, #256
        ld      de, (_p2c_dl_fill)
        or      a, a
        sbc     hl, de                  ; HL = свободно в буфере (4…256)
        or      a, a
        sbc     hl, bc
        jr      nc, title_copy_last     ; помещается всё
        add     hl, bc                  ; часть — свободное место
        jr      title_copy_part
title_copy_last:
        ld      h, b
        ld      l, c
title_copy_part:
        ex      (sp), hl                ; HL → слова, в стеке — длина части
        ex      de, hl                  ; DE → слова, HL = заполнено
        ld      a, h
        add     a, #>P2C_Z80_DL_BUFFER  ; буфер выровнен на 256
        ld      h, a
        ex      de, hl                  ; HL → слова, DE → место в буфере
        ex      (sp), hl                ; HL = длина части, в стеке — слова
        ld      a, c
        sub     a, l
        ld      c, a
        ld      a, b
        sbc     a, h
        ld      b, a                    ; BC = остаток после части
        push    bc
        ld      b, h
        ld      c, l
        ld      hl, (_p2c_dl_fill)
        add     hl, bc
        ld      (_p2c_dl_fill), hl
        pop     hl                      ; остаток
        ex      (sp), hl                ; HL → слова, в стеке — остаток
        ldir
        pop     bc
        jr      title_copy
title_copy_done:
        ld      a, #0xFF                ; следующий вывод p2c_blit16 задаст handle и CELL заново
        ld      (_p2c_ft_handle), a
        ld      (_p2c_ft_cell), a
        ret

; Поля блока HL → title_block_*.
title_load_block:
        ld      de, #title_block_items
        ld      bc, #TITLE_BLOCK_SIZE
        ldir
        ret

; Запись слов блока HL: выводы блока идут p2c_blit16 как обычно (заодно загружаются глифы), слова каждого вывода
; копируются из буфера display list в блок, смещение конца — в таблицу смещений. Затем список возвращается к
; прежнему месту: в кадр записанное не попадает (строка после DISPLAY или поверх неё пишет сам кадр). Буфер перед
; записью пуст, поэтому сброс полного буфера посреди записи ничего не теряет. Портит все регистры, кроме IX.
title_record_block:
        call    title_load_block
        call    _p2c_dl_flush
        ld      hl, (_p2c_dl_sent)
        ld      (title_record_sent), hl
        ld      a, #0xFF                ; блок задаёт handle и CELL сам
        ld      (_p2c_ft_handle), a
        ld      (_p2c_ft_cell), a
        ld      hl, (title_block_words)
        ld      (title_record_cursor), hl
        ld      hl, (title_block_offsets)
        ld      (hl), #0
        inc     hl
        ld      (hl), #0
        inc     hl
        ld      (title_record_offset), hl
        ld      hl, (title_block_items)
        ld      a, (title_block_count)
title_record_next:
        ld      (title_record_left), a
        ld      de, (_p2c_dl_fill)
        ld      (title_record_before), de
        ld      b, #1
        call    title_play              ; один вывод; title_ptr → следующая запись
        ld      de, (title_record_before)
        ld      hl, (_p2c_dl_fill)
        or      a, a
        sbc     hl, de
        jr      nc, title_record_tail   ; буфер не сбрасывался: слова с before до fill
        ld      hl, #256                ; сброс: слова с before до конца буфера и с его начала до fill
        or      a, a
        sbc     hl, de
        call    title_record_copy
        ld      de, #0
        ld      hl, (_p2c_dl_fill)
title_record_tail:
        call    title_record_copy
        ld      hl, (title_record_cursor)
        ld      de, (title_block_words)
        or      a, a
        sbc     hl, de
        ex      de, hl                  ; DE = байт слов после этого вывода
        ld      hl, (title_record_offset)
        ld      (hl), e
        inc     hl
        ld      (hl), d
        inc     hl
        ld      (title_record_offset), hl
        ld      hl, (title_ptr)
        ld      a, (title_record_left)
        dec     a
        jp      nz, title_record_next
        ld      hl, (title_record_sent)
        ld      (_p2c_dl_sent), hl
        ld      hl, #0
        ld      (_p2c_dl_fill), hl
        jp      title_copy_done

; HL байт буфера display list с позиции DE → слова блока.
title_record_copy:
        ld      a, h
        or      a, l
        ret     z
        ld      b, h
        ld      c, l
        ld      hl, #P2C_Z80_DL_BUFFER
        add     hl, de
        ld      de, (title_record_cursor)
        ldir
        ld      (title_record_cursor), de
        ret

; Вывод B записей с HL: изображение, x, y (по 2 байта) — p2c_blit16 (HL image, DE x, в стеке y).
; Портит все регистры, кроме IX.
title_play:
        ld      a, b
        or      a, a
        ret     z
title_play_next:
        ld      (title_count), a
        ld      c, (hl)
        inc     hl
        ld      b, (hl)                 ; BC = изображение
        inc     hl
        ld      e, (hl)
        inc     hl
        ld      d, (hl)                 ; DE = x
        inc     hl
        ld      a, (hl)
        inc     hl
        push    hl
        ld      h, (hl)
        ld      l, a                    ; HL = y
        ex      (sp), hl                ; в стеке y; HL → старший байт y
        inc     hl
        ld      (title_ptr), hl         ; следующая запись
        ld      h, b
        ld      l, c                    ; HL = изображение
        call    _p2c_blit16             ; снимает y
        ld      hl, (title_ptr)
        ld      a, (title_count)
        dec     a
        jr      nz, title_play_next
        ret

; Вывод B записей логотипа с HL: изображение (2 байта), слово VERTEX2F (4 байта). p2c_blit16 в точке (0, 0) — она
; всегда на экране — загружает изображение, если его ещё нет в RAM_G, и пишет handle, источник и вершину; вершина —
; последнее слово буфера display list — заменяется готовым словом. Вывода не было (счётчик p2c_ft_blits прежний:
; чёрный глиф, переполнение) — слова нет. Портит все регистры, кроме IX.
title_play_vertex:
        ld      a, b
        or      a, a
        ret     z
title_vertex_next:
        ld      (title_count), a
        ld      e, (hl)
        inc     hl
        ld      d, (hl)                 ; DE = изображение
        inc     hl
        ld      (title_ptr), hl         ; → слово вершины
        ld      a, (_p2c_ft_blits)
        ld      (title_blits), a
        ld      hl, #0
        push    hl                      ; y = 0
        ex      de, hl                  ; HL = изображение, DE = x = 0
        call    _p2c_blit16             ; снимает y
        ld      hl, #title_blits
        ld      a, (_p2c_ft_blits)
        cp      a, (hl)
        ld      hl, (title_ptr)
        ld      bc, #4
        jr      z, title_vertex_skip
        push    hl
        ld      hl, (_p2c_dl_fill)      ; 4…256: слово вершины только что записано
        ld      de, #P2C_Z80_DL_BUFFER - 4
        add     hl, de
        ex      de, hl                  ; DE → последнее слово буфера
        pop     hl
        ldir                            ; HL → следующая запись
        jr      title_vertex_done
title_vertex_skip:
        add     hl, bc
title_vertex_done:
        ld      a, (title_count)
        dec     a
        jr      nz, title_vertex_next
        ret

title_block_items:                      ; поля текущего блока (title_load_block)
        .dw     0
title_block_offsets:
        .dw     0
title_block_words:
        .dw     0
title_block_count:
        .db     0
TITLE_BLOCK_SIZE = 7
title_record_flag:
        .db     0
title_record_left:
        .db     0
title_record_sent:
        .dw     0
title_record_before:
        .dw     0
title_record_offset:
        .dw     0
title_record_cursor:
        .dw     0
title_blits:
        .db     0                       ; младший байт p2c_ft_blits до вывода
title_frame:
        .dw     0                       ; кадр, насыщенный до 16 бит
title_low:
        .db     0
title_starting_flag:
        .db     0                       ; поле starting кадра (≠ 0 — старт запрошен)
title_count:
        .db     0
title_ptr:
        .dw     0
title_line_ptr:
        .dw     0

        .include "p2c_z80_title.inc"
