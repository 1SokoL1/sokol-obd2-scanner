# Hardware preparation and bench testing

## 1. Current adapter

The project is currently targeting the user's existing ELM327 Wi-Fi adapter (SSID observed: `WIFLOBDII`). Do not buy another adapter before testing this one.

The app currently uses a raw TCP socket. The example address `192.168.0.10` and port `35000` are editable placeholders, not confirmed settings for this adapter. Check the adapter label/manual or inspect the network details after joining its Wi-Fi.

## 2. Choosing a future adapter

- Prefer a reputable, tested adapter with documented ELM327 command support and stable firmware.
- A genuine PIC18F25K80-based interface is often marketed as ELM327 v1.5, but version stickers and chip claims on low-cost clones are not proof of authenticity or compatibility.
- Bluetooth 4.0 alone does not guarantee iPhone compatibility. Confirm BLE GATT support and the adapter's documented service/characteristics or a supported iOS transport.
- Wi-Fi is the first transport implemented in this MVP. BLE is not implemented yet.

## 3. Bench test without the car

An OBD-II simulator can help test command framing and response parsing without running the engine. OBDSim is one open-source project to investigate. Confirm its current platform support and how it exposes a virtual serial/TCP endpoint before wiring it into this app.

A simulator does not prove compatibility with the real vehicle ECU, the physical ELM327 clone, or vehicle-specific VAG modules.

## 4. First test with the current app

1. Join `WIFLOBDII` in the phone's Wi-Fi settings.
2. Find the adapter's IP and TCP port. Do not assume the sample values in the app are correct.
3. Open SOKOL, enter the confirmed IP/port, and connect.
4. Press **Тест зв’язку (ATZ → RPM)**.
5. Save/copy the terminal log and share it with the developer if the test fails.

The test sends commands sequentially, waiting for the ELM prompt `>` after each:
- `ATZ` — reset / identify adapter.
- `ATE0` — echo off.
- `ATL0` — linefeeds off.
- `ATSP0` — automatic protocol selection.
- `010C` — request engine RPM.

For a valid Mode 01 PID 0C response, the payload contains `41 0C A B`; RPM is `((A * 256) + B) / 4`. Example: `41 0C 0B B8` gives 750 RPM.

## 6. iPhone Wi-Fi setup and iOS local-network permission

1. Join the adapter's Wi-Fi network (currently observed SSID: `WIFLOBDII`). A Wi-Fi network without internet can still carry local TCP traffic to the adapter. A request to `192.168.0.10` should use the local Wi-Fi route; cellular data is not normally used for that private-subnet destination.
2. First leave IPv4 configuration on **Automatic (DHCP)**. If the adapter does not provide a usable address, try manual IPv4 settings on the iPhone: IP address `192.168.0.11`, subnet mask `255.255.255.0`, Router left blank. Use this only if those values match the adapter's actual subnet and do not conflict with another device.
3. In the iOS app's `ios/Runner/Info.plist`, add a clear `NSLocalNetworkUsageDescription` explaining that SOKOL connects to the user's OBD-II adapter over the local Wi-Fi network. Without the local-network privacy declaration/permission, iOS may block or prompt for access to local devices. The app should handle a denied permission with a useful explanation.
4. No Bonjour service declaration is needed for a direct TCP connection to a known IP address unless the app later uses Bonjour discovery.
5. If connection fails, verify the iPhone's assigned IP, subnet, adapter IP/port, local-network permission, and that the phone remains connected to the adapter's Wi-Fi. Do not assume that disabling cellular data is the required fix.

## 5. Safety and interpretation

- For the RPM request, ignition must be on and the engine running. Do not attempt to operate the phone while driving.
- `NO DATA`, `?`, or no prompt may indicate unsupported command, no ECU response, wrong transport settings, or an adapter clone problem; capture the full log before diagnosing.
- `ATZ` does not reliably identify the real silicon or prove that an adapter is genuine.
- Generic ELM327 access does not imply access to ABS, SRS, immobilizer, coding, adaptations, or bidirectional tests.
