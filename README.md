# R2P2-nRF

This project runs [R2P2](https://github.com/picoruby/R2P2) (Ruby Rapid Portable Platform) on nRF52840.
It uses [picoruby-nRF](https://github.com/ryosk7/picoruby-nRF), a component to run [PicoRuby](https://github.com/picoruby/picoruby) on nRF52.

## Getting Started

### Preparation

- `arm-none-eabi-gcc`, `arm-none-eabi-objcopy`, `arm-none-eabi-size`
- Ruby and `rake`
- Nordic nRF5 SDK 17.1.0 placed at:
  `components/picoruby-nRF/nrf52/sdk/nRF5_SDK_17.1.0_ddde560`

### Setup

```sh
$ git clone --recursive https://github.com/ryosk7/R2P2-nRF.git
```

### Build

```sh
$ cd R2P2-nRF
$ make build
```

### Flash

1. Put the board into UF2 bootloader mode.
2. Copy `build/ssci_isp1807_dev_board/firmware.uf2` onto the mounted UF2 boot volume.
3. The board reboots and re-enumerates over USB.

### Connect

Open [https://picoruby.org/terminal](https://picoruby.org/terminal) in a WebSerial-compatible browser (e.g. Chrome or Edge), then click **Connect** and select the board's USB serial port.

You can also verify the USB MSC volume:

```sh
$ ls /Volumes/"R2P2 NRF52"
```

### Run in Renode

The firmware can also run in [Renode](https://renode.io)'s nRF52840.
Renode has no usable model of the USB device controller, so build with the
console on UARTE1 instead of USB CDC (the MSC disk is left out as well):

```sh
$ make build CONSOLE=uart
```

The image goes to `build/ssci_isp1807_dev_board-uart/`. On a board, the
console is on P0.06 (TX) and P0.08 (RX) at 115200 baud; override the pins
with `R2P2_UART_CONSOLE_TX_PIN` and `R2P2_UART_CONSOLE_RX_PIN`.

To try it by hand with Renode 1.17.1:

```sh
$ renode -e '$elf=@build/ssci_isp1807_dev_board-uart/<name>.out; include @tests/renode/r2p2.resc; showAnalyzer sysbus.uart1; start'
```

`tests/renode/r2p2.robot` boots the image and checks the shell and irb.
CI runs it on every push and pull request (`.github/workflows/renode.yml`).
To run it locally:

```sh
$ pip install --require-hashes -r tests/renode/requirements.txt
$ renode-test tests/renode/r2p2.robot --variable ELF:$PWD/build/ssci_isp1807_dev_board-uart/<name>.out
```

## Supported Environment

- **Build OS**: macOS
- **Device**: [SSCI ISP1807 Dev Board](https://www.switch-science.com/products/6100) (nRF52840)

## License

[R2P2-nRF](https://github.com/ryosk7/R2P2-nRF) is released under the [MIT License](https://github.com/ryosk7/R2P2-nRF/blob/master/LICENSE).
