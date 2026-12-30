// C interface of the vietkey engine. One engine per keyboard; calls must not overlap.
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct VkEngine VkEngine;

// Delete `del` characters, type `len` units of vk_text(), then let the key itself through
// if `pass` is set. Both can happen: a break character first corrects the word (tôl, tool).
// The edit must reach the app before the key, or Return submits the uncorrected word.
typedef struct { bool pass; uint8_t del, len; } VkEdit;

typedef struct {
    uint8_t method;     // 0 Telex, 1 VNI, 2 Simple Telex 1, 3 Simple Telex 2, 4 Telex and VNI
    uint8_t table;      // 0 Unicode, 1 TCVN3, 2 VNI Windows
    bool modern;        // hoà, thuý
    bool quick_start;   // f, j, w become ph, gi, qu when the word ends
    bool quick_end;     // g, h, k become ng, nh, ch when the word ends
    uint32_t first;     // extra first letters, bit 0 is a: f, j, w, z
    uint8_t fill;       // the tone key fills in what is missing: 1 forced marks (tiengs), 2 also letters (tgs, nhx)
} VkConfig;

VkEngine *vk_new(const VkConfig *config);
void vk_free(VkEngine *engine);
VkEdit vk_key(VkEngine *engine, uint8_t ch);    // printable ASCII, Return, Tab
VkEdit vk_number(VkEngine *engine, uint8_t digit);  // of the number pad: never a mark, also in VNI
VkEdit vk_backspace(VkEngine *engine);
/// The last letter came once more because its key is held down. False: there is no word.
bool vk_repeated(VkEngine *engine);
/// These ASCII letters are on the screen as typed: they passed before the engine was asked. It forgets all others.
void vk_as_on_screen(VkEngine *engine, const uint8_t *letters, size_t count);
VkEdit vk_undo(VkEngine *engine, bool cancelled);  // Esc; only passes when there is nothing to undo
void vk_reset(VkEngine *engine);                // the caret moved, or another app or window
void vk_focus_changed(VkEngine *engine);        // in the middle of a word: it is not rewritten at its end
const uint16_t *vk_text(const VkEngine *engine);
