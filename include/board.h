#ifndef R2P2_BOARD_H
#define R2P2_BOARD_H

/*
 * Board set-up that every console build needs, whether the console is
 * USB CDC (src/usb_runtime.c) or UARTE0 (src/uart_console.c).
 */

/* Start LFCLK and initialise app_timer. Safe to call more than once. */
void r2p2_board_clock_init(void);

/* Reboot into the UF2 bootloader. Does not return. */
void r2p2_reset_to_bootloader(void);

#endif
