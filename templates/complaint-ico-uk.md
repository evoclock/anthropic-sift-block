# Complain to the UK Information Commissioner's Office

Submit through the ICO's official form: **[Make a data protection complaint](https://ico.org.uk/make-a-complaint/personal-information-complaint/)**.

Complain to Anthropic first, and wait for its response: see [Check if you can complain](https://ico.org.uk/make-a-complaint/data-protection-complaints/check-if-you-can-complain/). Since 19 June 2026, controllers must have a process for data protection complaints ([section 164A of the Data Protection Act 2018](https://www.legislation.gov.uk/ukpga/2018/12/section/164A)). A complaint to Anthropic does not require a subject access request. If you also want a copy of your data, you can send the [access request](sar-anthropic.md); allow one month for it. Anthropic can extend a complex request by up to two further months if it gives notice and reasons within the first month. A short complaint to Anthropic is included below for use without an access request.

Anthropic's [privacy policy](https://www.anthropic.com/legal/privacy) names Anthropic Ireland, Limited as the controller for people in the UK, the EEA and Switzerland. UK residents can complain to the ICO.

## Complaint text

```text
To: Information Commissioner's Office
Subject: Data protection complaint against Anthropic Ireland, Limited: sharing of personal data with Sift
Requester: [Name and contact details]
Account email: [Email address / No account]
Products: [claude.ai / Claude Desktop / Other]
Period: [Dates / All available time]
Organisation: Anthropic Ireland, Limited, 6th Floor, South Bank House, Barrow Street, Dublin 4, D04 TR29, Ireland; privacy@anthropic.com; dpo@anthropic.com

I complain to the Commissioner under section 165 of the Data Protection Act 2018 and Article 77 of the UK GDPR.

1. Anthropic's claude.ai website and Claude Desktop load a script from s-cdn.anthropic.com, a DNS alias for b-0.hexagon-cdn.com. The TLS certificate for that server identifies Sift Science, Inc. The script sends identifiers, browser and device fingerprint data, page titles and URLs.
2. Evidence: [Describe observed evidence, for example: On (date), inspection of my device found (number) cached requests to Sift / the __ssid cookie. The requests occurred (before sign-in / after rejection of optional cookies / while signed in).]
3. [I did not give consent / I declined optional cookies] to the storage of or access to this information on my device.
4. Contact with Anthropic:
   a. [Date]: Submitted a complaint to Anthropic at privacy@anthropic.com and dpo@anthropic.com. [Or: state why no complaint was made to Anthropic.]
   b. [Date]: [Summary of response / No response.]
   c. [Date]: [Follow-up, if any.]
   d. [If applicable: Date: Submitted an Article 15 UK GDPR access request.]
   e. [If applicable: Date: One-month deadline for the access request expired. State whether Anthropic gave notice of an extension.]
5. Outstanding issues: [List unresolved matters.]
6. [If applicable: On (Date), I made a complaint to Anthropic under section 164A of the Data Protection Act 2018. Anthropic (did not acknowledge it within 30 days / did not take appropriate steps to respond / has not informed me of the outcome).]

I request that the Commissioner investigate compliance with:

7. UK GDPR Articles 5 (lawfulness, fairness, transparency and data minimisation), 6 (lawful basis), and 13 (information to be provided).
8. [If applicable: UK GDPR Articles 12 and 15 (subject access request).]
9. Regulation 6 of the Privacy and Electronic Communications (EC Directive) Regulations 2003 (storing information on, or accessing information from, terminal equipment).
10. [If applicable: Section 164A of the Data Protection Act 2018 (complaints by data subjects to controllers).]

Remedy requested:

11. [If applicable: A complete response to my access request.]
12. [Erasure of the data / Termination of this collection without valid consent / Other remedy.]

Attachments: [Copy of complaint to Anthropic, any access request, Anthropic's replies, and redacted evidence.]

[Name]
[Date]
```

## Complaint to Anthropic without an access request

Send to Anthropic before complaining to the ICO. A subject access request is not required.

```text
To: privacy@anthropic.com, dpo@anthropic.com
Subject: Data protection complaint: collection and sharing of personal data with Sift
Complainant: [Name and contact details]
Account email: [Email address / No account]
Products: [claude.ai / Claude Desktop / Other]
Period: [Dates / All available time]

This is a complaint under section 164A of the Data Protection Act 2018. Record it as a data protection complaint and refer it to the privacy team or Data Protection Officer.

1. Anthropic's claude.ai website and Claude Desktop load a script from s-cdn.anthropic.com, a DNS alias for b-0.hexagon-cdn.com. The TLS certificate for that server identifies Sift Science, Inc. The script sends identifiers, browser and device fingerprint data, page titles and URLs.
2. Evidence: [Describe observed evidence.]
3. [I did not give consent / I declined optional cookies] to the storage of or access to this information on my device.
4. Outcome requested: [Erasure of the data / Termination of this collection without valid consent / Other remedy.]
5. Acknowledge this complaint within 30 days, investigate it, and inform me of the outcome.

[Name]
[Date]
```

The controller complaint procedure in [section 164A of the Data Protection Act 2018](https://www.legislation.gov.uk/ukpga/2018/12/section/164A) was inserted by section 103 of the Data (Use and Access) Act 2025. It came fully into force on **19 June 2026** under [regulation 3(a) of S.I. 2026/82](https://www.legislation.gov.uk/uksi/2026/82/regulation/3/made). A controller must facilitate complaints, acknowledge them within 30 days, take appropriate steps to respond without undue delay, and inform the complainant of the outcome. Include the optional complaint items above only if you made such a complaint.

Send only the evidence needed to support the complaint. Background:

- [David Bellamy's evidence repository](https://github.com/DavidBellamy/claude-sift-beacon-evidence)
- [KireiStudios' investigation](https://www.willitrunai.com/lab/investigations/claude-desktop-telemetry-before-sign-in)

This is a template, not legal advice.
