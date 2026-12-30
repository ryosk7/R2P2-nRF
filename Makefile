BOARD ?= ssci_isp1807_dev_board
VM    ?= MRUBYC

VERSION   := $(shell git describe --tags --abbrev=0 2>/dev/null || echo "v0.0.0")
BUILDDATE := $(shell date +%Y%m%d)
REVISION  := $(shell git rev-parse --short HEAD 2>/dev/null || echo "unknown")

# The variant is part of the path AND of the artefact name.
#
# Of the flags: the two configurations disagree about
# MRBC_TASK_SCHEDULER_HOOK, which picoruby-irq/include/irq.h turns into
# PICORB_IRQ_EVENT_BRIDGE, so sharing an object directory produces a
# silently mismatched image rather than a rebuild.
#
# Of the name: the Thread image reclaims the SoftDevice region and
# erases it on first flash, which is one-way. Two files that differ in
# that respect must not be able to arrive with the same name -- a user
# picking the wrong one has no way back without the recovery image.
NRF52_VARIANT := $(if $(filter 1,$(NRF52_THREAD)),-thread)

# Where the console goes. usb (the default) is the product: USB CDC ACM
# plus the MSC disk. uart puts the console on UARTE1 and leaves the USB
# stack out, for running the firmware in Renode, whose nRF52840 model has
# no usable USBD -- see tests/renode/. Part of the path and the name, as
# with the variant above: the two images must not overwrite each other.
CONSOLE ?= usb
ifeq ($(filter usb uart,$(CONSOLE)),)
$(error CONSOLE must be usb or uart, not '$(CONSOLE)')
endif
CONSOLE_VARIANT := $(if $(filter uart,$(CONSOLE)),-uart)

PROJECT_NAME := R2P2-nRF52-$(VM)-$(BOARD)$(NRF52_VARIANT)$(CONSOLE_VARIANT)-$(VERSION)-$(BUILDDATE)-$(REVISION)

ROOT := $(abspath .)
BUILD_DIR := $(ROOT)/build/$(BOARD)$(NRF52_VARIANT)$(CONSOLE_VARIANT)
SRC_DIR := $(ROOT)/src
INCLUDE_DIR := $(ROOT)/include
BUILD_CONFIG_DIR := $(ROOT)/build_config
COMPONENTS_DIR := $(ROOT)/components
PICORUBY_NRF52_DIR := $(COMPONENTS_DIR)/picoruby-nRF
PICORUBY_NRF52_ROOT := $(PICORUBY_NRF52_DIR)
PICORUBY_DIR := $(PICORUBY_NRF52_ROOT)/picoruby
GENERATED_MRB_DIR := $(BUILD_DIR)/mrb
MAIN_TASK_RB := $(PICORUBY_NRF52_ROOT)/mrblib/main_task.rb
MAIN_TASK_C := $(GENERATED_MRB_DIR)/main_task.c
PICORBC := $(PICORUBY_DIR)/build/mrbc/default/bin/mrbc
MRUBY_CONFIG := $(PICORUBY_NRF52_ROOT)/build_config/nrf52.rb
LIBMRUBY_FILE := $(PICORUBY_DIR)/build/nrf52$(NRF52_VARIANT)/lib/libmruby.a
GNU_PREFIX ?= arm-none-eabi
empty :=
space := $(empty) $(empty)

CC := $(GNU_PREFIX)-gcc
OBJCOPY := $(GNU_PREFIX)-objcopy
SIZE := $(GNU_PREFIX)-size

include $(PICORUBY_NRF52_ROOT)/build_config/nrf52-sdk.mk
include $(BUILD_CONFIG_DIR)/$(BOARD).mk
include $(PICORUBY_NRF52_ROOT)/build_config/picoruby-nrf52-ports.mk

OBJ_DIR := $(BUILD_DIR)/obj
FIRMWARE_OUT := $(BUILD_DIR)/$(PROJECT_NAME).out
FIRMWARE_HEX := $(BUILD_DIR)/$(PROJECT_NAME).hex
FIRMWARE_BIN := $(BUILD_DIR)/$(PROJECT_NAME).bin
FIRMWARE_UF2 := $(BUILD_DIR)/$(PROJECT_NAME).uf2
# A single image carrying the SoftDevice as well as the firmware, for
# getting back from a Thread build. See the recovery target below.
RECOVERY_HEX := $(BUILD_DIR)/$(PROJECT_NAME)-recovery.hex
RECOVERY_UF2 := $(BUILD_DIR)/$(PROJECT_NAME)-recovery.uf2
SOFTDEVICE_HEX ?= $(ROOT)/tmp/isp1807_breakout_bootloader-0.6.3-58-g34cd2d2_s140_6.1.1.hex
SDK_ROOT := $(NRF5_SDK_ROOT)
LINKER_SCRIPT := $(NRF52_LINKER_SCRIPT)
SDK_CONFIG_DIR := $(NRF52_SDK_CONFIG_DIR)
STARTUP_SRC := $(NRF52_STARTUP_SRC)

SRC_FILES := $(PICORUBY_NRF52_PORT_SRCS)

ifeq ($(NRF52_THREAD),1)
# Referenced by OpenThread's platform layer: nrf_ecb for AES-ECB in the
# radio driver's security path, nrfx_nvmc for its settings storage.
SRC_FILES += \
	$(SDK_ROOT)/modules/nrfx/hal/nrf_ecb.c \
	$(SDK_ROOT)/modules/nrfx/drivers/src/nrfx_nvmc.c
endif

SRC_FILES += \
	$(SRC_DIR)/main.c \
	$(SRC_DIR)/board.c \
	$(SRC_DIR)/hal.c \
	$(SRC_DIR)/picoruby_platform_stubs.c \
	$(SRC_DIR)/picoruby_runtime.c \
	$(SRC_DIR)/serial_transport.c \
	$(SRC_DIR)/usb_cdc_transport.c \
	$(SRC_DIR)/usb_device.c \
	$(SRC_DIR)/usb_msc_storage.c \
	$(SRC_DIR)/usb_runtime.c \
	$(MAIN_TASK_C) \
	$(STARTUP_SRC) \
	$(SDK_ROOT)/components/libraries/util/app_error.c \
	$(SDK_ROOT)/components/libraries/util/app_error_handler_gcc.c \
	$(SDK_ROOT)/components/libraries/util/app_error_weak.c \
	$(SDK_ROOT)/components/libraries/timer/app_timer2.c \
	$(SDK_ROOT)/components/libraries/timer/drv_rtc.c \
	$(SDK_ROOT)/components/libraries/usbd/app_usbd.c \
	$(SDK_ROOT)/components/libraries/usbd/app_usbd_core.c \
	$(SDK_ROOT)/components/libraries/usbd/app_usbd_serial_num.c \
	$(SDK_ROOT)/components/libraries/usbd/app_usbd_string_desc.c \
	$(SDK_ROOT)/components/libraries/usbd/class/cdc/acm/app_usbd_cdc_acm.c \
	$(SDK_ROOT)/components/libraries/usbd/class/msc/app_usbd_msc.c \
	$(SDK_ROOT)/components/libraries/util/app_util_platform.c \
	$(SDK_ROOT)/components/libraries/fstorage/nrf_fstorage.c \
	$(SDK_ROOT)/components/libraries/fstorage/nrf_fstorage_nvmc.c \
	$(SDK_ROOT)/components/libraries/hardfault/nrf52/handler/hardfault_handler_gcc.c \
	$(SDK_ROOT)/components/libraries/hardfault/hardfault_implementation.c \
	$(SDK_ROOT)/components/libraries/util/nrf_assert.c \
	$(SDK_ROOT)/components/libraries/atomic_fifo/nrf_atfifo.c \
	$(SDK_ROOT)/components/libraries/atomic/nrf_atomic.c \
	$(SDK_ROOT)/components/libraries/balloc/nrf_balloc.c \
	$(SDK_ROOT)/components/libraries/memobj/nrf_memobj.c \
	$(SDK_ROOT)/components/libraries/queue/nrf_queue.c \
	$(SDK_ROOT)/components/libraries/ringbuf/nrf_ringbuf.c \
	$(SDK_ROOT)/components/libraries/experimental_section_vars/nrf_section_iter.c \
	$(SDK_ROOT)/components/libraries/sortlist/nrf_sortlist.c \
	$(SDK_ROOT)/components/libraries/strerror/nrf_strerror.c \
	$(SDK_ROOT)/integration/nrfx/legacy/nrf_drv_clock.c \
	$(SDK_ROOT)/integration/nrfx/legacy/nrf_drv_power.c \
	$(SDK_ROOT)/components/drivers_nrf/nrf_soc_nosd/nrf_nvic.c \
	$(SDK_ROOT)/components/drivers_nrf/nrf_soc_nosd/nrf_soc.c \
	$(SDK_ROOT)/modules/nrfx/soc/nrfx_atomic.c \
	$(SDK_ROOT)/modules/nrfx/drivers/src/nrfx_clock.c \
	$(SDK_ROOT)/modules/nrfx/drivers/src/nrfx_power.c \
	$(SDK_ROOT)/modules/nrfx/drivers/src/nrfx_saadc.c \
	$(SDK_ROOT)/modules/nrfx/drivers/src/prs/nrfx_prs.c \
	$(SDK_ROOT)/modules/nrfx/drivers/src/nrfx_systick.c \
	$(SDK_ROOT)/modules/nrfx/drivers/src/nrfx_usbd.c \
	$(SDK_ROOT)/modules/nrfx/hal/nrf_nvmc.c \
	$(SDK_ROOT)/modules/nrfx/mdk/system_nrf52840.c \
	$(SDK_ROOT)/external/utf_converter/utf.c

ifeq ($(CONSOLE),uart)
# src/uart_console.c provides the r2p2_usb_* console API in place of the
# USB stack, so everything that only USB uses goes.
SRC_FILES := $(filter-out \
	$(SRC_DIR)/serial_transport.c \
	$(SRC_DIR)/usb_%.c \
	%/app_usbd.c %/app_usbd_core.c %/app_usbd_serial_num.c \
	%/app_usbd_string_desc.c %/app_usbd_cdc_acm.c %/app_usbd_msc.c \
	%/nrfx_usbd.c %/utf.c, \
	$(SRC_FILES)) \
	$(SRC_DIR)/uart_console.c
endif

INC_DIRS := $(PICORUBY_NRF52_PORT_INCS)

INC_DIRS += \
	$(INCLUDE_DIR) \
	$(PICORUBY_DIR)/include \
	$(PICORUBY_DIR)/mrbgems/picoruby-machine/include \
	$(PICORUBY_DIR)/mrbgems/picoruby-io-console/include \
	$(PICORUBY_DIR)/mrbgems/picoruby-require/include \
	$(PICORUBY_DIR)/mrbgems/picoruby-mrubyc/lib/mrubyc/src \
	$(SDK_CONFIG_DIR) \
	$(SDK_ROOT)/components \
	$(SDK_ROOT)/components/libraries/timer \
	$(SDK_ROOT)/components/libraries/util \
	$(SDK_ROOT)/components/libraries/log \
	$(SDK_ROOT)/components/libraries/log/src \
	$(SDK_ROOT)/components/libraries/usbd \
	$(SDK_ROOT)/components/libraries/usbd/class/cdc \
	$(SDK_ROOT)/components/libraries/usbd/class/cdc/acm \
	$(SDK_ROOT)/components/libraries/usbd/class/msc \
	$(SDK_ROOT)/components/libraries/balloc \
	$(SDK_ROOT)/components/libraries/block_dev \
	$(SDK_ROOT)/components/libraries/ringbuf \
	$(SDK_ROOT)/components/libraries/hardfault/nrf52 \
	$(SDK_ROOT)/components/libraries/hardfault \
	$(SDK_ROOT)/components/libraries/atomic_fifo \
	$(SDK_ROOT)/components/libraries/atomic \
	$(SDK_ROOT)/components/libraries/memobj \
	$(SDK_ROOT)/components/libraries/queue \
	$(SDK_ROOT)/components/libraries/experimental_section_vars \
	$(SDK_ROOT)/components/libraries/sortlist \
	$(SDK_ROOT)/components/libraries/strerror \
	$(SDK_ROOT)/components/libraries/delay \
	$(SDK_ROOT)/components/toolchain/cmsis/include \
	$(SDK_ROOT)/components/drivers_nrf/nrf_soc_nosd \
	$(SDK_ROOT)/integration/nrfx \
	$(SDK_ROOT)/integration/nrfx/legacy \
	$(SDK_ROOT)/modules/nrfx \
	$(SDK_ROOT)/modules/nrfx/drivers/include \
	$(SDK_ROOT)/modules/nrfx/hal \
	$(SDK_ROOT)/modules/nrfx/mdk \
	$(SDK_ROOT)/external/utf_converter

CPPFLAGS := $(addprefix -I,$(INC_DIRS))
# Must match FLASH_LFS in the linker scripts.
CPPFLAGS += -DLFS_FLASH_TARGET_OFFSET=0x000C4000 -DLFS_FLASH_BLOCK_COUNT=48
ifeq ($(NRF52_THREAD),1)
# Must mirror build_config/nrf52.rb: picoruby-irq/include/irq.h derives
# PICORB_IRQ_EVENT_BRIDGE from this, and the rake half and this half would
# otherwise disagree about the enum it gates.
CPPFLAGS += -DMRBC_TASK_SCHEDULER_HOOK=1 -DNRF52_THREAD_ENABLED=1
endif
CPPFLAGS += \
	-DR2P2_USB_VENDOR_ID=$(R2P2_USB_VENDOR_ID) \
	-DR2P2_USB_PRODUCT_ID=$(R2P2_USB_PRODUCT_ID) \
	-DR2P2_USB_MANUFACTURER=\"$(subst $(space),\$(space),$(R2P2_USB_MANUFACTURER))\" \
	-DR2P2_USB_PRODUCT=\"$(subst $(space),\$(space),$(R2P2_USB_PRODUCT))\" \
	-DR2P2_USB_CONFIGURATION=\"$(subst $(space),\$(space),$(R2P2_USB_CONFIGURATION))\" \
	-DR2P2_USB_CDC_CONSOLE_ENABLED_DEFAULT=$(R2P2_USB_CDC_CONSOLE_ENABLED_DEFAULT) \
	-DR2P2_USB_CDC_DATA_ENABLED_DEFAULT=$(R2P2_USB_CDC_DATA_ENABLED_DEFAULT) \
	-DR2P2_USB_MSC=$(R2P2_USB_MSC) \
	-DR2P2_USB_HID=$(R2P2_USB_HID) \
	-DR2P2_USB_MIDI=$(R2P2_USB_MIDI)
CPPFLAGS += $(PICORUBY_NRF52_CPPFLAGS)
ifeq ($(CONSOLE),uart)
# src/uart_console.c owns UARTE1, so picoruby-uart leaves NRF52_UART1 out.
CPPFLAGS += -DPICORB_UART_NRF52_NO_UARTE1
endif
CPPFLAGS += \
	-DPICORB_VM_MRUBYC \
	-DNRF52840_XXAA \
	-DCONFIG_GPIO_AS_PINRESET \
	-DFLOAT_ABI_HARD \
	-DAPP_TIMER_V2 \
	-DAPP_TIMER_V2_RTC1_ENABLED

CFLAGS := \
	-std=gnu11 \
	-Os \
	-g3 \
	-mcpu=cortex-m4 \
	-mthumb \
	-mabi=aapcs \
	-mfloat-abi=hard \
	-mfpu=fpv4-sp-d16 \
	-Wall \
	-Wextra \
	-Werror \
	-Wno-unused-parameter \
	-Wno-expansion-to-defined \
	-Wno-array-bounds \
	-ffunction-sections \
	-fdata-sections \
	-fno-strict-aliasing \
	-fno-builtin \
	-fshort-enums

# -u _printf_float: newlib-nano drops %f/%g from printf unless this symbol
# is forced in. mrbc_format_float snprintf("%g")s every Float, so without
# it every Float prints as ".0" -- the empty conversion, plus the ".0"
# the formatter appends when it finds no '.' or 'e' in the result.
LDFLAGS := \
	-mcpu=cortex-m4 \
	-mthumb \
	-mabi=aapcs \
	-mfloat-abi=hard \
	-mfpu=fpv4-sp-d16 \
	-Wl,--gc-sections \
	-specs=nano.specs \
	-u _printf_float \
	-L$(SDK_ROOT)/modules/nrfx/mdk \
	-T$(LINKER_SCRIPT)

LDLIBS := $(LIBMRUBY_FILE)
ifeq ($(NRF52_THREAD),1)
# --start-group is required, not tidiness: the 802.15.4 radio driver
# references otRandomNonCryptoGetUint32 from libopenthread-mtd.a, which
# appears earlier on the line, and a single pass leaves it undefined.
LDLIBS += -Wl,--start-group $(OPENTHREAD_LIBS) -Wl,--end-group
endif
LDLIBS += -lc -lnosys -lm

define object_path
$(OBJ_DIR)/$(subst /,_,$(basename $(1))).o
endef

OBJECTS := $(foreach src,$(SRC_FILES),$(call object_path,$(src)))
# rake generates Prism's headers, which the port sources include. Being
# the first rule, this would otherwise become what a bare `make` builds.
.DEFAULT_GOAL := build
$(OBJECTS): | $(LIBMRUBY_FILE)
DEPS := $(OBJECTS:.o=.d)

.PHONY: build clean FORCE

build: $(FIRMWARE_UF2)

ifeq ($(wildcard $(SDK_ROOT)/components/toolchain/gcc/Makefile.common),)
$(error nRF5 SDK not found at $(SDK_ROOT). Place $(NRF5_SDK_VERSION) under $(PICORUBY_NRF52_ROOT)/nrf52/sdk/)
endif

ifeq ($(NRF52_THREAD),1)
ifeq ($(wildcard $(OPENTHREAD_LIB_DIR)/libopenthread-mtd.a),)
$(error OpenThread not built at $(OPENTHREAD_LIB_DIR). Run: make openthread-setup)
endif
endif



$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

$(OBJ_DIR):
	mkdir -p $(OBJ_DIR)

$(GENERATED_MRB_DIR):
	mkdir -p $(GENERATED_MRB_DIR)

$(MAIN_TASK_C): FORCE $(MAIN_TASK_RB) $(LIBMRUBY_FILE) | $(GENERATED_MRB_DIR)
	$(PICORBC) -Bmain_task -o$(abspath $@) $(abspath $(MAIN_TASK_RB))

# Always ask rake, never guess.
#
# This used to depend on $(MRUBY_CONFIG) alone, which meant a change to
# any gem source -- mrblib, src/, a new gem -- left a stale libmruby.a in
# place and the link failed on symbols that plainly existed in the tree.
# rake already tracks those inputs; the Makefile's job is to run it, not
# to decide whether it needs to.
.PHONY: $(LIBMRUBY_FILE)
$(LIBMRUBY_FILE): $(MRUBY_CONFIG)
	cd $(PICORUBY_DIR) && MRUBY_CONFIG=$(abspath $(MRUBY_CONFIG)) rake

define compile_rule
$(call object_path,$(1)): $(1) | $(OBJ_DIR)
	$(CC) $(CPPFLAGS) $(CFLAGS) -MMD -MP -c $$< -o $$@
endef

$(foreach src,$(SRC_FILES),$(eval $(call compile_rule,$(src))))

$(FIRMWARE_OUT): $(OBJECTS) | $(BUILD_DIR)
	$(CC) $(OBJECTS) $(LDFLAGS) $(LDLIBS) -o $@
	$(SIZE) $@

$(FIRMWARE_HEX): $(FIRMWARE_OUT)
	$(OBJCOPY) -O ihex $< $@

$(FIRMWARE_BIN): $(FIRMWARE_OUT)
	$(OBJCOPY) -O binary $< $@

$(FIRMWARE_UF2): $(FIRMWARE_HEX)
	ruby $(ROOT)/tools/uf2conv.rb -c -f $(R2P2_UF2_FAMILY) -o $@ $<

# ot-nrf528xx is a git clone plus a cmake build, so unlike the nRF5 SDK --
# which needs a licence click and stays a manual placement -- it can be
# reproduced here. The option set is the one the firmware is sized for:
# MTD only, and every feature that would drag in DTLS turned off. Turning
# OT_JOINER back on alone costs roughly 30 mbedtls_ssl_* symbols.
#
# Pinned to a commit, not a branch: the linker map and the flash budget
# were measured against this tree, and OpenThread decides where its
# settings live from its own source (src/src/flash.c), so a moving ref
# can change what the firmware writes to flash without anything here
# changing.
OPENTHREAD_REPO ?= https://github.com/openthread/ot-nrf528xx.git
OPENTHREAD_REF  ?= c1fe23b91fa423897da947f127a34be653702af8

.PHONY: openthread-setup
openthread-setup:
	@command -v cmake >/dev/null || { echo "cmake is required"; exit 1; }
	@command -v ninja >/dev/null || { echo "ninja is required"; exit 1; }
	if [ ! -d "$(OPENTHREAD_ROOT)/.git" ]; then \
	  git clone $(OPENTHREAD_REPO) "$(OPENTHREAD_ROOT)"; \
	fi
	git -C "$(OPENTHREAD_ROOT)" rev-parse -q --verify "$(OPENTHREAD_REF)^{commit}" >/dev/null || \
	  git -C "$(OPENTHREAD_ROOT)" fetch origin
	git -C "$(OPENTHREAD_ROOT)" checkout -q "$(OPENTHREAD_REF)"
	git -C "$(OPENTHREAD_ROOT)" submodule update --init --recursive
	cmake -S "$(OPENTHREAD_ROOT)" -B "$(OPENTHREAD_BUILD)" -G Ninja \
	  -DNRF_PLATFORM=nrf52840 \
	  -DCMAKE_TOOLCHAIN_FILE="$(OPENTHREAD_ROOT)/src/nrf52840/arm-none-eabi.cmake" \
	  -DCMAKE_BUILD_TYPE=MinSizeRel \
	  -DOT_PLATFORM=external \
	  -DOT_MTD=ON -DOT_FTD=OFF -DOT_RCP=OFF \
	  -DOT_APP_CLI=OFF -DOT_APP_NCP=OFF -DOT_APP_RCP=OFF \
	  -DOT_JOINER=OFF -DOT_COMMISSIONER=OFF -DOT_COAP=OFF -DOT_COAPS=OFF \
	  -DOT_DNS_CLIENT=OFF -DOT_DHCP6_CLIENT=OFF -DOT_ECDSA=OFF \
	  -DOT_SRP_CLIENT=OFF -DOT_TCP=OFF -DOT_BORDER_AGENT=OFF \
	  -DOT_LOG_OUTPUT=NONE
	cmake --build "$(OPENTHREAD_BUILD)"
	@echo "OpenThread ready at $(OPENTHREAD_LIB_DIR)"

# Recovery image: SoftDevice + firmware in one UF2.
#
# Only meaningful for the non-Thread build -- the Thread firmware has no
# SoftDevice by design. Needed because the way back from a Thread image
# is not "flash the old .uf2": that erased the SoftDevice, so the
# bootloader starts the app at MBR_SIZE where the Thread vector table
# still sits. Restoring the SoftDevice alone does not help either,
# because the UF2 path marks the stale application bank valid. The two
# must arrive together, converted in one pass -- concatenating two .uf2
# files does not work, the bootloader invalidates numBlocks when it sees
# a second value.
.PHONY: recovery
recovery: $(RECOVERY_UF2)

$(RECOVERY_UF2): $(FIRMWARE_HEX) $(SOFTDEVICE_HEX)
ifeq ($(NRF52_THREAD),1)
	$(error recovery is for the non-Thread build; run without NRF52_THREAD=1)
endif
	ruby $(ROOT)/tools/merge_sd_hex.rb $(SOFTDEVICE_HEX) $(FIRMWARE_HEX) $(RECOVERY_HEX)
	ruby $(ROOT)/tools/uf2conv.rb -c -f $(R2P2_UF2_FAMILY) -o $@ $(RECOVERY_HEX)
	@echo "Recovery image: $@"

clean:
	rm -rf $(BUILD_DIR)

-include $(DEPS)
