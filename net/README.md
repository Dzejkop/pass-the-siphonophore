# Co-op

Solo runs immediately and needs no connection. A room code is valid only on the relay where the room was created. The player who hosts runs the simulation. When the host leaves, the room closes.

## On one computer

- **Desktop** — Open two matching builds. Choose **Host room** in the first client's co-op panel. The desktop game starts a local relay at `ws://127.0.0.1:9080` automatically if needed. Enter the five-letter code in the second client and join.
- **Browser** — With the `web` folder beside the Windows executable, run `Siphonophore.exe --headless -- --serve` to start both the web server and the relay. Open [the game](http://127.0.0.1:9176/) in two windows, host in one and join in the other. Keep the host window visible as inactive tabs may pause simulation. For a separate web export folder, add `--www=ABSOLUTE_PATH` after `--serve`. The web server only serves local clients.
- **Standalone relay** — From the project folder, run `godot --headless --script res://net/relay.gd` or use `Siphonophore.exe --headless -- --relay` with the packaged build. Use a console wrapper to see logs and stop it with Ctrl+C. Start just one relay per address and port.

Try a handoff. The sandbox starts with a shared Lantern and Echo. Collect the Lantern, click to light it, pull it free and have the other player drag it onto their tail. Both views should show the Lantern glowing. Disconnect the second player and check that the Lantern drops. Rejoin and check that only one of each segment exists.

## Optional private LAN

Use only with trusted peers. The development relay uses unencrypted WebSockets and a join code. There is no public server.

1. On one computer, start the relay with that computer's specific private IPv4 address. Replace the example in one of these commands.

   ```sh
   godot --headless --script res://net/relay.gd -- --bind=192.168.1.42
   ```

   ```powershell
   .\Siphonophore.exe --headless -- --relay --bind=192.168.1.42
   ```

2. On **every** client, including the host, enter the same address in the co-op panel, for example `ws://192.168.1.42:9080`. Use matching game builds. Host a room, then share the code with the other players.
3. Stop the relay when done. The default bind remains `127.0.0.1`. Only this loopback address and explicit addresses in `10.0.0.0/8`, `172.16.0.0/12` or `192.168.0.0/16` are accepted. The optional `--port=9100` flag changes the relay port. Use the same port in every client.

## Test

Run `godot --headless --script res://net/smoke.gd` from the project folder. It starts a temporary loopback listener on an OS-assigned port and runs a host and two clients. The process exits with code 0 after checking rejection, join, input validation, a guest collecting and lighting the Lantern, the Lantern dropping when its carrier leaves, a late join and host departure. Both guests must see exactly one Lantern and one Echo throughout.

## Handoff

- `session.gd` handles the game connection and signals. The host runs gameplay locally. Guests send absolute commands with button counters and receive complete snapshots. Bump `BUILD` for incompatible changes and update `_valid_input` when changing the required input fields.
- `room_relay.gd` only knows rooms and sockets. Guests send binary payloads to the host, prefixed by the relay with their four-byte little-endian ID. The host broadcasts binary snapshots unchanged. Each room has a host with ID 1 and up to five guests with IDs that increase on every join. Room state lives in memory.
- `relay_service.gd` runs the same relay in the packaged game and the standalone script. New segment types stay in Godot's simulation and require no relay updates.
