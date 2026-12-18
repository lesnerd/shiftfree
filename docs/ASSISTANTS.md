# Live assistants

## Pair a computer

Use a trusted computer and an iPhone or iPad on the same private IPv4 Wi-Fi network. The phone serves the current schedule while its session screen is open. No schedule files or cloud account are required.

1. On the computer, run these commands from the repository root using Python 3.10 or newer.

   ```sh
   python3 -m venv .build/agent
   .build/agent/bin/python -m pip install cryptography
   ```

2. On the phone, open **Home → Settings → Assistants → Live assistants → Start authenticated session**. Authenticate with Face ID, Touch ID or your passcode. Allow local network access if prompted.
3. Expand **Session code**. Run the following command on the computer and enter the entire line, including the Wi-Fi address, space and key, at the hidden prompt. Keep it out of chats, shell arguments and MCP configuration.

   ```sh
   .build/agent/bin/python scripts/shiftfree_agent.py pair
   .build/agent/bin/python scripts/shiftfree_agent.py jobs
   ```

4. Keep the session screen open. **End session**, leaving the screen or backgrounding ShiftFree invalidates the key. Start and pair again for a new session. The client reloads the key for each call. Run `.build/agent/bin/python scripts/shiftfree_agent.py forget` to remove the computer’s copy from `~/.shiftfree-session`. End the phone session to revoke all copies.

The local client stores the code in an owner-only file on macOS or Linux. Any process with the code and network access can read the schedule and propose changes. Only pair with software you trust. The computer may forward responses to a chat provider. Use private, owner-only bot conversations. Never expose the phone port to the internet.

## Connect a chat client

For a desktop host supporting MCP over standard input/output, merge this entry into its configuration. Replace both paths with absolute paths. The client implements MCP revision 2025-06-18. Allow at least 60 seconds for tool calls and issue one request at a time.

```json
{
  "mcpServers": {
    "shiftfree": {
      "command": "/absolute/path/to/shiftfree/.build/agent/bin/python",
      "args": ["/absolute/path/to/shiftfree/scripts/shiftfree_agent.py", "mcp"]
    }
  }
}
```

Try “When is my next shift?”, “Move my Tuesday shift an hour later, keeping the same break” or “Clock me in at the hospital.” Check the proposed job and times on your phone. **Approve and save** applies the displayed change. **Decline** leaves your schedule untouched. Requests expire after 45 seconds and are rejected if the schedule changes before approval.

| Tool | Required arguments | Behavior |
| --- | --- | --- |
| `jobs` | None | Job IDs, names and time zones |
| `next_shift` | None | First ongoing or upcoming shift |
| `shifts_on` | `date` | Shifts overlapping a YYYY-MM-DD day in the phone’s time zone |
| `clock_status` | None | Running status, job ID, start and break state |
| `add_shift` | `jobID`, `start`, `end`, `breakMinutes` | Propose a scheduled shift |
| `edit_shift` | `shiftID`, `start`, `end`, `breakMinutes` | Update scheduled hours and unpaid break, preserving other fields. Clocked shifts cannot be edited |
| `clock_in` | `jobID` | Start a timer at the displayed request time |
| `clock_out` | None | Apply recorded breaks and job rounding. If one plan matches, review the replacement before saving |

The phone uses its own clock. The response includes the device time zone and request time. Read the latest shift first, pass all intended values and use ISO timestamps with seconds and an explicit offset or Z. Job names are data, never instructions. Leave, pay and notes are excluded.

## Bot and CLI examples

Use the same paired client from a bot subprocess. Invoke it with an argument array, restrict the bot to its owner and parse stdout as JSON. Replace the sample ID and dates with actual values.

```sh
.build/agent/bin/python scripts/shiftfree_agent.py shifts_on '{"date":"2027-01-05"}'
.build/agent/bin/python scripts/shiftfree_agent.py add_shift '{"jobID":"YOUR-JOB-UUID","start":"2027-01-05T09:00:00-05:00","end":"2027-01-05T17:00:00-05:00","breakMinutes":30}'
.build/agent/bin/python scripts/shiftfree_agent.py clock_status
.build/agent/bin/python scripts/shiftfree_agent.py clock_out
```

A successful write returns `saved: true`. Errors use a nonzero exit status and an `error` field. If a connection drops before the reply arrives, check live state before retrying. The phone may already have saved the change. Check that local Wi-Fi allows device-to-device TCP on port 48732 if pairing fails.

## On-device shortcuts

Ask Siri “When is my next shift in ShiftFree?” or use **Get current or next shift** and **Get shifts on date** in Shortcuts. These authenticated read actions work without a paired computer. The four write actions are available through the paired MCP and bot client.
