/*
 * The r2p2_usb_* console API over UARTE1, built instead of the USB stack
 * when CONSOLE=uart (see the Makefile).
 *
 * It exists so the firmware can run in Renode, whose nRF52840 model has
 * no usable USBD: tests/renode/ drives the shell and irb through it. It
 * also works on a board with a serial adapter on the pins below.
 *
 * UARTE1, not UARTE0: picoruby-uart serves both units and defines both
 * interrupt handlers, so the console polls instead of taking an
 * interrupt, and takes the second unit so that a Ruby program -- or a
 * test of picoruby-uart -- still has NRF52_UART0. Opening NRF52_UART1
 * from Ruby takes the console away.
 *
 * The data channel and the MSC disk do not exist in this build.
 */
#include "r2p2_nrf52_usb.h"

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

#include "board.h"
#include "nrf.h"

#if !defined(R2P2_UART_CONSOLE_TX_PIN)
  #define R2P2_UART_CONSOLE_TX_PIN 6
#endif
#if !defined(R2P2_UART_CONSOLE_RX_PIN)
  #define R2P2_UART_CONSOLE_RX_PIN 8
#endif

#define CONSOLE_UARTE NRF_UARTE1
#define TX_CHUNK_SIZE 64
#define RX_RING_SIZE 256

/* EasyDMA reads and writes RAM only, so both directions go through these. */
static uint8_t tx_chunk[TX_CHUNK_SIZE];
static volatile uint8_t rx_byte;

static uint8_t rx_ring[RX_RING_SIZE];
static uint16_t rx_head;
static uint16_t rx_tail;

static void rx_start(void) {
  CONSOLE_UARTE->RXD.PTR = (uint32_t)&rx_byte;
  CONSOLE_UARTE->RXD.MAXCNT = 1;
  CONSOLE_UARTE->EVENTS_ENDRX = 0;
  CONSOLE_UARTE->TASKS_STARTRX = 1;
}

void r2p2_usb_init(void) {
  r2p2_board_clock_init();

  CONSOLE_UARTE->PSEL.TXD = R2P2_UART_CONSOLE_TX_PIN;
  CONSOLE_UARTE->PSEL.RXD = R2P2_UART_CONSOLE_RX_PIN;
  CONSOLE_UARTE->BAUDRATE = UARTE_BAUDRATE_BAUDRATE_Baud115200;
  CONSOLE_UARTE->CONFIG = 0;  /* 8N1, no flow control */
  CONSOLE_UARTE->ENABLE = UARTE_ENABLE_ENABLE_Enabled;
  rx_start();
}

/*
 * Move a received byte into the ring and receive the next one. Bytes that
 * arrive while nothing polls wait in the UARTE's small receive FIFO, so a
 * long stretch without polling can drop input; the shell and irb poll
 * whenever they wait for a key.
 */
void r2p2_usb_task(void) {
  if (!CONSOLE_UARTE->EVENTS_ENDRX) {
    return;
  }
  CONSOLE_UARTE->EVENTS_ENDRX = 0;
  if (CONSOLE_UARTE->RXD.AMOUNT == 1) {
    uint16_t next = (uint16_t)((rx_head + 1u) % RX_RING_SIZE);
    if (next != rx_tail) {
      rx_ring[rx_head] = rx_byte;
      rx_head = next;
    }
  }
  CONSOLE_UARTE->TASKS_STARTRX = 1;
}

/* A UART cannot tell whether anyone is listening. */
bool r2p2_usb_connected(void) {
  return true;
}

bool r2p2_usb_channel_connected(r2p2_usb_channel_t channel) {
  return channel == R2P2_USB_CHANNEL_CONSOLE;
}

size_t r2p2_usb_write(r2p2_usb_channel_t channel, const uint8_t *data, size_t length) {
  if (channel != R2P2_USB_CHANNEL_CONSOLE) {
    return 0;
  }
  size_t done = 0;
  while (done < length) {
    size_t n = length - done;
    if (n > TX_CHUNK_SIZE) {
      n = TX_CHUNK_SIZE;
    }
    memcpy(tx_chunk, &data[done], n);
    CONSOLE_UARTE->TXD.PTR = (uint32_t)tx_chunk;
    CONSOLE_UARTE->TXD.MAXCNT = n;
    CONSOLE_UARTE->EVENTS_ENDTX = 0;
    CONSOLE_UARTE->TASKS_STARTTX = 1;
    while (!CONSOLE_UARTE->EVENTS_ENDTX) {
    }
    done += n;
  }
  return done;
}

size_t r2p2_usb_bytes_available(r2p2_usb_channel_t channel) {
  r2p2_usb_task();
  if (channel != R2P2_USB_CHANNEL_CONSOLE) {
    return 0;
  }
  return (size_t)((rx_head + RX_RING_SIZE - rx_tail) % RX_RING_SIZE);
}

int r2p2_usb_read(r2p2_usb_channel_t channel) {
  if (r2p2_usb_bytes_available(channel) == 0) {
    return -1;
  }
  int c = rx_ring[rx_tail];
  rx_tail = (uint16_t)((rx_tail + 1u) % RX_RING_SIZE);
  return c;
}

void r2p2_usb_disconnect(void) {
}
