# Sallaha v2 — ServiceDesk Plus setup (optional, 15 minutes)

Sallaha already works with ServiceDesk Plus today: SDP turns every e-mail to `servicedesk@company.example` into a request. Smart tickets add a **fixed tag** to the subject so SDP can classify them automatically. **Nothing breaks without these rules**: requests simply arrive like today's e-mail requests, with the suggested category written in the body for the technician.

## 1. What a Sallaha request looks like

```
Subject:  [SAL-T:password] Password change / reset - SAP ERP
Body:     Request sent with Sallaha (self-healing IT assistant)

          Description:
          <the user's own words>

          Topic: Password change / reset (password)
          Suggested SDP category: IT Operation > user request
          Suggested SDP item: SAP (Application Production) Reset password
          Which system: SAP ERP
          Employee code: 12345

          User / Computer / Site / Sallaha version
Attachment: Sallaha-request-<id>.txt  (PC snapshot + recent Sallaha checks)
```

The subject never contains free text, so a rule that matches `[SAL-T:password]` can be trusted.

## 2. Business rules (Admin > Automation > Business Rules > Requests, "on create")

Add one rule per topic. Condition on **both** the subject tag and the requester's domain:

| Condition (Subject contains) | AND Requester e-mail ends with | Set Category > Subcategory (> Item) | Group (your choice) |
|---|---|---|---|
| `[SAL-T:password]` | `@company.example` | IT Operation > user request > User Account Password Issue | |
| `[SAL-T:printer-setup]` | `@company.example` | Technical Support > Issue in PC Software > issue printer | |
| `[SAL-T:printer-problem]` | `@company.example` | Technical Support > Printer HW | |
| `[SAL-T:share-access]` | `@company.example` | Service Requests IT Operation > Microsoft APPs > Access Shared Folder | |
| `[SAL-T:email]` | `@company.example` | Technical Support > (Outlook / e-mail subcategory) | |
| `[SAL-T:network]`, `[SAL-T:software-problem]`, ... | `@company.example` | see `app/config/tickets.json` (`sdpCategory`, `sdpSubcategory`, `sdpItem`) | |

Topic ids and their suggested categories live in `app/config/tickets.json`; adjust them to your own SDP categories.

Tip: for the password topic you can add a second condition on the subject suffix (`- SAP ERP`, `- SAP HCM`) to route SAP ERP resets to the SAP team and SAP HCM / SuccessFactors resets to HR systems.

## 2b. No ticket left unassigned (any e-mail sent to servicedesk@company.example)

Tickets that arrive without a group/technician (people write To: or Cc: the mailbox, or Sallaha is not involved) are fixed by rules in SDP, not in Sallaha. Same menu: Admin > Automation > Business Rules > Requests, "on create", rules run top to bottom.

1. Sallaha tickets: put the Group column of the table above to work (for example `[SAL-T:password]` with SAP in the subject > SAP team; printer, network, hardware > Help Desk).
2. Everything else, by what SDP already knows about the requester: condition Requester's Department (or Site / Job title) is `Sales` > Group Sales support; `Logistics` > Logistics support; and so on. This needs the sender to exist as a requester in SDP (mail from a known address matches automatically).
3. Everything else, by words in the Subject or Description: `SAP`, `SuccessFactors`, `HCM` > SAP; `printer`, `network`, `outlook`, `password` > Help Desk.
4. Last rule, no condition (catch-all): Group = Help Desk, so nothing stays unassigned. Keep it at the bottom.
5. Inside each group, let the rule pick the technician (round robin or load balance) instead of leaving it for someone to take.
6. Safety net: a saved view "Unassigned" plus a notification to the Help Desk lead for requests unassigned after 15 minutes.

Needs from IT: the exact SDP group names and which department goes to which group.

## 2c. What the live SDP does today (checked 8 Dec 2026, read from the last 600 requests)

- Mail to servicedesk@ becomes a request with Mode = E-Mail. Category and Group are set by SDP itself from the words in the mail (not from the sender's department): 19 incident Business Rules map Category to Group (for example IT Operation to Help Desk, SAP to SAP Basis / FI / HCM / Sales), possibly with Zia prediction; not yet confirmed which.
- Groups (one per site, same names): Application Development & Support team, Help Desk, Infra-Network, Microsoft, Service -Microsoft, Service-Network, Patch Management, SAP Basis, SAP Sales, SAP BM, SAP FI, SAP HCM, SAP MM, SAP DDIC & SAP*, SAP SCC4.
- Technician Auto Assign is on (Round Robin inside the group, incidents and service requests). Its "Exclude Requests" list skipped every Mode = E-Mail request, which is why mailed tickets stayed without a technician. Changed on 8 Dec 2026: E-Mail requests whose Category is "Sales systems Support" are no longer excluded (rule: (Mode = E-Mail OR Category empty OR Category = Service Request New Project Request) AND Category is not Sales systems Support). To undo, delete the AND row and Save.
- Correction (8 Dec 2026, checked on live tickets): Help Desk mail is NOT reliably excluded. Some mailed Help Desk requests are auto-assigned at creation ("Technician assigned to request through Tech Auto Assign", performed by System) and some stay unassigned; the cause is not found yet.
- Group comes from Category/Sub Category rules. The Help Desk rule only matches a list of Sub Categories (PC hardware, PC software, PC Windows, Printer, Projector and the phone items). A Technical Support ticket with another Sub Category (for example "How to") is created with no group, and Technician Auto Assign then picks any technician in the system, even one outside Help Desk and SAP Sales. The "Exclude Requests" screen has no Group column, so this cannot be blocked there; it needs a group rule for those tickets (not done: owner decided to leave the rules as they are for now).
- The Sales rule (Category = Sales systems Support or Call center systems Support, on create) sets group SAP Sales, and Auto Assign then picks inside the group. In the 40 tickets of 8 Dec every assigned technician was a member of the ticket's group; four Sales tickets had the group but no technician.
- Closure Rules require Category, Sub Category and Item before a request is closed or resolved, so technicians must classify before closing.
- Sallaha mail carries `[SAL-T:<topic>]`. No existing rule reads that tag yet; until one sets Category (and so Group), a Sallaha ticket is classified like any other mail.

## 2d. Ticket from Sallaha without e-mail (version 3.2.0)

`TicketPortalUrl` in `config\sallaha.config.json` (shipped: `https://servicedesk.company.example/app/itdesk/`). The button opens that address in the default browser and copies the request text to the clipboard; the user chooses New Incident, pastes it into the description and submits. Because the user creates the ticket, the SDP knows the requester and takes the Site from Active Directory, then its own rules and Auto Assign route it. Sallaha does not choose the group and does not call the SDP API. Set `TicketPortalUrl` to `""` to go back to e-mail (`HelpdeskMailbox`).

## 3. Optional: send directly instead of "review then Send"

`TicketSendMode` = `display` (default) opens the e-mail for the user to press Send. After the rules above are tested, IT may set `send`; a copy then stays in the user's Sent Items. We recommend keeping `display` for the pilot.

## 4. What IT gets

- Requests that arrive already classified, with the user's words, the system name and the employee code already filled in.
- A technical snapshot attached, so the first call "what is your PC name?" disappears.
- The tag lets you report in SDP on how many requests Sallaha prepared (filter Subject contains `[SAL-T:`).

## 5. Request reference and status (version 4.1)
Every request now carries a random 8-character reference: the subject reads `[SAL-T:<topic>][SAL-R:<ref>] <title>`, and the body has a line
`Reference: SAL-R:<ref>`. The reference holds no personal data. A business rule that keys on `[SAL-T:` keeps working unchanged.
`tools\Export-RequestStatus.ps1` reads the requests whose subject contains `SAL-R:` through the SDP REST v3 list call and publishes only
id + one of six status words (see CENTRAL-FILES.md). Status mapping (checked on the live SDP on 14 Dec 2026: its statuses are Open, On Hold, Resolved, Closed, Canceled): Open without a technician -> received; Open with a technician -> inprogress;
On Hold -> onhold; Resolved -> resolved; Closed -> closed; Canceled -> cancelled. The number shown to the employee is the request number people know (display_id), not the 18-digit internal id.
This SDP is the Cloud edition: use `-Cloud` with OAuth (see the header of `tools\Export-RequestStatus.ps1`), an API key does not exist there.
Checked live (read-only, signed-in session): the list call with `search_criteria` on the subject and the fields used by the tool return the expected shape. Not yet run end to end: the OAuth token step and a request that really carries `[SAL-R:...]` (none exists until the first request is sent from a Sallaha PC).

### New topics: SDP names (checked against the SDP export Category_Grops_Item_ServiceDesk.xlsx, 14 Dec 2026)
Every category, subcategory and item below exists in the export (a script compared all 24 topics; `None` means no fitting item exists).
| Topic id | Category > Subcategory | Item |
|---|---|---|
| phishing | Cybersecurity > Security Incident / Potential Breach | Phishing Email Reporting |
| sap-access | Service Requests SAP System > Authority request | Adding Authority |
| mfa | IT Operation > user request | User Account MFA Issue |
| vpn | IT Operation > Security Systems | issue in FortiClient Application |
| website-unblock | IT Operation > Security Systems | Website Blocked Issue |
| shared-mailbox | Service Requests IT Operation > Email Request | Access to shared mailbox |
| sharepoint-access | Service Requests IT Operation > Microsoft APPs | None (no fitting item) |
| new-joiner | On-Boarding request > New Joiner | New Joiner Request |
| meeting-room, phone-scanner | Technical Support > Issue in PC hardware | issue in other hardware |
| slow-pc | Technical Support > Issue in PC Windows | None (no fitting item) |
