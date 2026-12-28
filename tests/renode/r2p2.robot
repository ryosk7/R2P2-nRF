*** Comments ***
Boots a CONSOLE=uart build of R2P2-nRF in Renode and talks to its shell.
Run with renode-test, passing the image:

    renode-test tests/renode/r2p2.robot --variable ELF:$PWD/build/<board>-uart/<name>.out

*** Settings ***
Suite Setup         Renode Suite Setup
Suite Teardown      Renode Suite Teardown
Test Setup          Reset Emulation
Test Teardown       Renode Test Teardown
Resource            ${RENODEKEYWORDS}

*** Variables ***
${ELF}              ${EMPTY}
${UART}             sysbus.uart1
${PROMPT}           $>
${IRB_PROMPT}       irb>

*** Keywords ***
Create R2P2 Machine
    Should Not Be Empty    ${ELF}    msg=Pass the image with --variable ELF:<path to the .out>
    Execute Command    $elf=@${ELF}
    Execute Command    include @${CURDIR}/r2p2.resc
    # Virtual time: the timeouts below do not depend on how fast the runner is.
    Create Terminal Tester    ${UART}    timeout=60    defaultPauseEmulation=True

Boot To Shell
    Create R2P2 Machine
    Start Emulation
    Wait For Line On Uart    [r2p2] mrbc run
    Wait For Line On Uart    Starting shell...
    # Typing before the prompt is lost: wait for it.
    Wait For Prompt On Uart    ${PROMPT}

*** Test Cases ***
Should Boot To The Shell
    Boot To Shell

Should Run A Shell Command
    Boot To Shell
    Write Line To Uart    hello
    Wait For Line On Uart    Hello

Should Evaluate Ruby In Irb
    Boot To Shell
    Write Line To Uart    irb
    Wait For Prompt On Uart    ${IRB_PROMPT}
    # The answer appears nowhere in what is typed, so the echo cannot pass for it.
    Write Line To Uart    6*7+1000
    Wait For Line On Uart    => 1042

Should Read Random Bytes
    Boot To Shell
    Write Line To Uart    irb
    Wait For Prompt On Uart    ${IRB_PROMPT}
    Write Line To Uart    require 'random'
    Wait For Prompt On Uart    ${IRB_PROMPT}
    # 8 bytes from the RNG, and Random.rand gives an Integer.
    Write Line To Uart    Random.urandom(8).size*1000+Random.rand(10).class.to_s.size
    Wait For Line On Uart    => 8007

Should Apply TZ To Time
    Boot To Shell
    Write Line To Uart    irb
    Wait For Prompt On Uart    ${IRB_PROMPT}
    # JST-9 is nine hours east of UTC, so the epoch reads 09:00 local.
    Write Line To Uart    ENV["TZ"]="JST-9"
    Wait For Prompt On Uart    ${IRB_PROMPT}
    Write Line To Uart    Time.at(0).hour
    Wait For Line On Uart    => 9
