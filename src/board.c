#include "board.h"

#include "app_error.h"
#include "app_timer.h"
#include "nrf.h"
#include "nrf_clock.h"
#include "nrf_drv_clock.h"
#include "nrf_wdt.h"
#include "nrfx_clock.h"

void r2p2_board_clock_init(void) {
  ret_code_t ret;

  /*
   * A HFCLKSTARTED event left over from before this boot would be taken as
   * our own start: nrfx_clock's handler reads the event without checking
   * INTEN, so the first POWER_CLOCK interrupt -- the LFCLK request below
   * raises one -- marks HFCLK on and every later request skips starting
   * the crystal. The radio and USB then run from HFINT.
   */
  if (!nrf_clock_hf_is_running(NRF_CLOCK_HFCLK_HIGH_ACCURACY)) {
    nrf_clock_event_clear(NRF_CLOCK_EVENT_HFCLKSTARTED);
  }

  ret = nrf_drv_clock_init();
  if (ret != NRF_SUCCESS && ret != NRF_ERROR_MODULE_ALREADY_INITIALIZED) {
    APP_ERROR_CHECK(ret);
  }

  nrf_drv_clock_lfclk_request(NULL);
  /*
   * A soft reset does not stop the WDT, and nrf_drv_clock_init then takes
   * LFCLK as started and never triggers LFCLKSTART. The RTCs need that
   * task even while the WDT keeps the RC oscillator on.
   */
  if (nrf_wdt_started()) {
    nrfx_clock_lfclk_start();
  }
  while (!nrf_drv_clock_lfclk_is_running()) {
  }

  ret = app_timer_init();
  if (ret != NRF_SUCCESS && ret != NRF_ERROR_MODULE_ALREADY_INITIALIZED) {
    APP_ERROR_CHECK(ret);
  }
}

/*
 * Ask the bootloader for UF2 mode on the next boot.
 *
 * 0x57 is DFU_MAGIC_UF2_RESET (Adafruit bootloader, src/main.c:109). It
 * takes the usb_init() branch and enumerates CDC+MSC, which is the
 * drag-and-drop route this call exists to reach. The OTA magics -- 0xA8
 * DFU_MAGIC_OTA_RESET and 0xB1 DFU_MAGIC_OTA_APPJUM -- instead take
 *
 *     if (_ota_dfu) { if (!_sd_inited) mbr_init_sd(); ble_stack_init(); }
 *
 * and wait for a host speaking the BLE DFU protocol. Nothing here can
 * satisfy that. 0x4e (serial only) and 0x6d (skip) are the remaining
 * magics and are not what is wanted either.
 *
 * Worth knowing about the path we do take: uf2_dfu reaches
 * bootloader_dfu_start(_ota_dfu, 3000, true), so if USB does not
 * enumerate within three seconds -- a board on battery, say -- the
 * bootloader restarts into the application rather than sitting in DFU.
 *
 * GPREGRET is written directly: the firmware links nrf_soc_nosd and
 * never enables a SoftDevice, so sd_power_gpregret_set does not apply.
 *
 * Note the double-reset cell the bootloader uses for the two-tap route
 * is a different mechanism and is not reachable from here -- it requires
 * RESETREAS.RESETPIN (src/main.c:255), which a software reset does not
 * set.
 */
#define R2P2_DFU_MAGIC_UF2_RESET 0x57

__attribute__((weak)) void r2p2_reset_to_bootloader(void) {
  NRF_POWER->GPREGRET = R2P2_DFU_MAGIC_UF2_RESET;
  NVIC_SystemReset();
}
