# Claude routine for DayMate: Teams, email and ERP working hours

Run this as a **scheduled routine** in your company's Claude, with the **Microsoft 365** and **Fantacode ERP**
connectors enabled. It summarises yesterday's Teams chats and Outlook email, adds this month's timesheet
hours from the ERP, and sends everything to your DayMate endpoint (Cloudflare Worker or your own server; same API).

## Before you paste the prompt

1. **Schedule:** every day at **8:00 AM IST**. Each run summarises the previous day, so weekends are covered too.
   DayMate checks at 8:20 AM and shows a notification when the summary arrives.
2. **Connectors:** enable **Microsoft 365** and **Fantacode ERP** for this routine.
3. **Network:** allow your endpoint's host (for example `teams.example.com` or `….workers.dev`) in the routine
   environment's allowed hosts.
4. **Keep the write key out of the prompt.** Store it in the routine's environment instead:
   - environment variable `DAYMATE_ENDPOINT` = your endpoint address, e.g. `https://teams.example.com`
   - secret `DAYMATE_WRITE_KEY` = your **WRITE_KEY**, or a *network secret* for the endpoint host that adds the
     header `Authorization: Bearer <WRITE_KEY>`; then drop the `-H "Authorization: …"` part of the command below.

## The prompt (copy everything in the box)

```text
You are my daily work summariser. Every run, summarise YESTERDAY's Microsoft Teams activity AND Outlook email, add my working hours from the Fantacode ERP timesheet, and send it all to my DayMate endpoint.

STRICT RULES
- Use the Microsoft 365 and Fantacode ERP connectors ONLY to read. Never send, post, reply, react, edit, delete, forward, move, flag, approve, submit, apply for, schedule, create or mark anything as read in Teams, Outlook, the ERP or anywhere else. If a step would need a write action, skip it.
- Send the result ONLY to my DayMate endpoint (step 6). Do not send it, or any message content, anywhere else.
- Do not copy passwords, keys, tokens, bank or personal ID numbers, salary amounts or health details into the summary. Summarise around them.
- My time zone is IST (India Standard Time, Asia/Kolkata, UTC+05:30). "Yesterday" means 00:00–23:59 IST of the previous day.

WHAT MATTERS TO ME
1. NEEDS MY ATTENTION: I am @mentioned or named; someone asks me a question, asks for my review, approval, input or decision; a task or deadline is assigned to me; an escalation, blocker, incident or customer issue involves me or my work; my manager or lead writes to me directly; a question to me is still unanswered.
2. PULSE: anything about Pulse (its work, releases, issues, decisions, deadlines, metrics, people). Show Pulse items before others of the same importance.
3. Everything else that happened: decisions, changes, announcements, updates and outcomes, in short form. Leave out greetings, thanks, jokes, emoji-only replies and routine chatter.

STEPS
1. Work out yesterday's date and today's date (YYYY-MM-DD) in my time zone.

2. TEAMS: using the Microsoft 365 connector, read my Teams messages from yesterday: 1:1 chats, group chats, meeting chats, and channel messages in teams I belong to (if the connector allows it). Skip system messages. If there is a lot, cover the 30 most active conversations and anything where I am @mentioned or asked something directly.

3. EMAIL: using the Microsoft 365 connector, read ALL emails I received yesterday in my Inbox (and emails I sent yesterday, for context on what I replied to). Group them by conversation/thread.
   - Summarise every meaningful thread: what it is about, what was decided or asked, and what is still open.
   - Put newsletters, marketing and automated notifications (build/CI, ticket bots, calendar auto-replies) together in ONE line, e.g. "Email: 14 automated/newsletter emails (Jira 6, Jenkins 5, others 3), nothing for you."
   - Flag emails that still need my reply (asked something and I have not replied in that thread).

4. ERP TIMESHEET: using the Fantacode ERP connector, read MY OWN data only, for every date from the 1st of LAST month through today:
   - my timesheet entries: the total hours I logged per day (add up all projects/tasks of the same day);
   - my leaves in that range AND any already applied for the rest of this month and next month: date, leave type exactly as the ERP names it (Casual Leave, Sick Leave, Vacation Leave, Festive Leave, Leave Without Pay, …), whether it is a half day, whether it is paid, and its status (approved / pending / rejected / cancelled). A leave spanning several days is one entry per day;
   - company holidays in this month and next month (date and name).
   Do not calculate totals or targets: DayMate does that. If the ERP connector is not available or returns nothing, leave "timesheet" out of the JSON and mention it in "diagnostics".

5. Write everything as JSON in EXACTLY this shape (no extra text around it), and save it to a file summary.json:
{
  "date": "YYYY-MM-DD (yesterday)",
  "generatedAt": <current time as Unix epoch milliseconds>,
  "account": "Claude routine",
  "highlights": [
    "Email: <N> received, <M> threads, <K> need your reply",
    "4 to 8 short sentences covering the most important things across Teams and email. Start email items with 'Email: ' and Pulse items with 'Pulse: '"
  ],
  "actions": [
    {"text": "What I need to do or answer, who asked, and by when if known", "source": "Teams chat/channel name, or 'Email · <sender name>'"}
  ],
  "chats": [
    {"name": "Teams chat/channel name, or 'Chat with <person>' for 1:1, or 'Email: <subject>' for an email thread",
     "count": <number of messages/emails that day>,
     "points": ["up to 3 short bullet points: what was discussed, decided, or is still open"]}
  ],
  "timesheet": {
    "source": "Fantacode ERP",
    "asOf": "YYYY-MM-DD (the last date whose hours are included, normally yesterday or today)",
    "days": [{"date": "YYYY-MM-DD", "hours": <total hours logged that day, number>}],
    "leaves": [{"date": "YYYY-MM-DD", "type": "<leave type as in the ERP>", "half": <true|false>, "paid": <false only for leave without pay, otherwise true>, "status": "approved|pending|rejected|cancelled"}],
    "holidays": [{"date": "YYYY-MM-DD", "name": "<holiday name>"}]
  },
  "diagnostics": {"model": "Claude routine", "mode": "Claude routine", "messages": <Teams messages read>, "emails": <emails read>, "timesheetDays": <entries in timesheet.days>, "chatsWithMessages": <number of entries in 'chats'>}
}
   Rules for the JSON:
   - Plain, short English. Each highlight and point under 160 characters.
   - The first highlight is always the email overview line.
   - "actions": everything from NEEDS MY ATTENTION, from both Teams and email, most urgent first (Pulse first at the same urgency). Never miss an unanswered question to me. Use [] if none.
   - "chats": include every meaningful email thread and Teams conversation from yesterday. Order: things needing me first, then Pulse, then the rest by activity. Leave out small talk and the automated emails (they are already in the one overview line).
   - "timesheet.days": only days with hours logged; hours as numbers (7.5, not "7:30").
   - If there was nothing about Pulse, do not invent anything.
   - If there were no messages or emails at all, still send the JSON with "highlights": ["No Teams messages or emails yesterday."] and empty lists (and the timesheet).

6. Send it with this exact command (and nothing else that sends data):
   curl -sS -X POST "$DAYMATE_ENDPOINT/summaries" -H "Authorization: Bearer $DAYMATE_WRITE_KEY" -H "Content-Type: application/json" --data @summary.json
   The answer should be {"ok":true,"date":"YYYY-MM-DD"}. If not, retry once after 30 seconds. If it still fails, stop and report the error.

7. Finish with ONE line only, without the summary content:
   "Sent DayMate summary for <date>: <N> Teams messages, <E> emails, <C> conversations, <T> timesheet days."
```

## How DayMate counts the hours

- **Month:** from the previous salary date up to the day before this month's salary date. Work done **on** the
  salary date counts for the next month.
- **Salary date:** the last working day of the month. Sundays and the 2nd and 4th Saturdays are off, and so are
  company holidays from the ERP; the salary date moves back to the previous working day.
- **Leave:** every paid leave type adds **6.8 h** (half day **3.4 h**); leave without pay adds nothing; rejected or
  cancelled leave is ignored. Company holidays add no hours and don't lower the target.
- **Goals:** **150 h** minimum, **160 h** target. The Home card shows the total, what is still needed, and the hours per
  remaining working day.

## Test it once

Run the routine manually once, then in DayMate tap **Teams → Check now**. Home shows the "<Month> hours" card,
and the Teams tab shows yesterday's summary with Highlights, Might need your action, and By chat.
