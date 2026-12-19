AS = ca65
LD = ld65

ASFLAGS += -I include
ASFLAGS += -g
ASFLAGS += --cpu 65C02

BUILD_DIR = build
CONF_DIR = config
report := $(subst /,_,$(target))

# Common resources
#COMMON_DEPS = \
#	include/io.inc

# Kernal resources
KERNEL_SOURCES = \
	kernel/sys/common.asm \
	kernel/sys/signature.asm \
	kernel/sys/jmptable.asm \
	kernel/drivers/i2c.asm \
	kernel/drivers/ps2kbd.asm \
	kernel/drivers/sdcard.asm \
	kernel/drivers/terminal.asm \
	kernel/shell/shell.asm \
	kernel/sys/device.asm \
	kernel/sys/errors.asm \
	kernel/sys/irq.asm \
	kernel/sys/mem.asm \
	kernel/sys/misc.asm \
	kernel/sys/nmi.asm \
	kernel/sys/reset.asm \
	kernel/sys/vectors.asm \
	kernel/sys/file.asm \
	kernel/util/jsrfar.asm \
	kernel/util/fetch.asm \
	kernel/util/numformat.asm \
	kernel/util/stash.asm \
	kernel/util/lzsa.asm

KEYMAP_SOURCES = \
	keymap/keymap.asm

FONT_SOURCES = \
	font/PXLfont88665B-RF2.4-Latin9.asm

FAT32_SOURCES = \
	fat32/fat32.s \
	fat32/mkfs.s \
	fat32/sdcard.s \
	fat32/text_input.s \
	fat32/match.s \
	fat32/main.s

BANK_BINS = \
	$(BUILD_DIR)/kernel.bin \
	$(BUILD_DIR)/keymap.bin \
	$(BUILD_DIR)/font.bin \
	$(BUILD_DIR)/fat32.bin \

KERNEL_OBJS = $(addprefix $(BUILD_DIR)/, $(KERNEL_SOURCES:.asm=.o))
KEYMAP_OBJS  = $(addprefix $(BUILD_DIR)/, $(KEYMAP_SOURCES:.asm=.o))
FONT_OBJS  = $(addprefix $(BUILD_DIR)/, $(FONT_SOURCES:.asm=.o))
FAT32_OBJS  = $(addprefix $(BUILD_DIR)/, $(FAT32_SOURCES:.s=.o))

# Wrapper for findsymbols that escapes the output and guards against non-zero exit codes
define findsymbols
$(strip \
	$(shell ${BUILD_DIR}/../findsymbols $(1) $(2)) \
	$(if \
		$(filter 0,$(firstword $(.SHELLSTATUS) 0)),, \
		$(error findsymbols failed with exit code $(.SHELLSTATUS)) \
	)
)
endef

# Targets
all: $(BUILD_DIR)/rom.bin

clean:
	rm -r build

# Combine all banks to one bin file
$(BUILD_DIR)/rom.bin: $(BANK_BINS)
	cat $(BANK_BINS) > $@

# Assemble bank
$(BUILD_DIR)/%.o: %.asm
	@mkdir -p $$(dirname $@)
	$(AS) $(ASFLAGS) $< -o $@ -l $(BUILD_DIR)/$(subst /,_,$@).lst

$(BUILD_DIR)/%.o: %.s
	@mkdir -p $$(dirname $@)
	$(AS) $(ASFLAGS) $< -o $@ -l $(BUILD_DIR)/$(subst /,_,$@).lst

# Bank 0: ROM
$(BUILD_DIR)/kernel.bin: $(KERNEL_OBJS) $(CONF_DIR)/kernel.cfg $(CONF_DIR)/ram.inc
	@mkdir -p $$(dirname $@)
	cc65 -E -o $(BUILD_DIR)/kernel.cfg $(CONF_DIR)/kernel.cfg
	$(LD) -C $(BUILD_DIR)/kernel.cfg $(KERNEL_OBJS) -o $@ -Ln $(BUILD_DIR)/kernel.sym -m $(BUILD_DIR)/kernel.map

# Bank 1: keymap
$(BUILD_DIR)/keymap.bin: $(KEYMAP_OBJS) $(KEYMAP_DEPS) 
	@mkdir -p $$(dirname $@)
	cc65 -E -o $(BUILD_DIR)/keymap.cfg $(CONF_DIR)/keymap.cfg
	$(LD) -C $(BUILD_DIR)/keymap.cfg $(KEYMAP_OBJS) -o $@ -m $(BUILD_DIR)/keymap.map -Ln $(BUILD_DIR)/keymap.sym

# Bank 2: font
$(BUILD_DIR)/font.bin: $(FONT_OBJS) $(FONT_DEPS) 
	@mkdir -p $$(dirname $@)
	cc65 -E -o $(BUILD_DIR)/font.cfg $(CONF_DIR)/font.cfg
	$(LD) -C $(BUILD_DIR)/font.cfg $(FONT_OBJS) -o $@

# Bank 3: FAT32
$(BUILD_DIR)/fat32.bin: $(FAT32_OBJS) $(FAT32_DEPS) $(CONF_DIR)/fat32.cfg
	@mkdir -p $$(dirname $@)
	cc65 -E -o $(BUILD_DIR)/fat32.cfg $(CONF_DIR)/fat32.cfg
	$(LD) -C $(BUILD_DIR)/fat32.cfg $(FAT32_OBJS) -o $@ -m $(BUILD_DIR)/fat32.map -Ln $(BUILD_DIR)/fat32.sym \
	$(call findsymbols,${BUILD_DIR}/kernel.sym,bank_save fat32_bufptr fat32_lfn_bufptr fat32_ptr fat32_ptr2 krn_ptr1) \
	$(call findsymbols,${BUILD_DIR}/kernel.sym,fat32_dirent fat32_errno fat32_readonly fat32_size skip_mask)
