# Sample files for trying imports

Every name, email, phone number and org here is made up. Emails use `example.org`, and phone numbers are in the 555-01xx range that's never given out.

Import them only into the **Debug** copy of Roster, never the real one.

| File | What it tries |
|---|---|
| `messy-people.csv` | The acceptance file: a byte order mark, Windows line endings, quotes, line breaks inside cells, an Organization column with two orgs in one cell, tags, a row with the same email as another, and a row with no name |
| `google-contacts.csv` | Google Contacts' own headings, with a second email, an address split into parts, and Google's labels |
| `orgs-with-semicolons.csv` | Orgs, with semicolons between cells as European Excel writes them, Windows-1252 text, two ways of writing a date, and a checkbox column |
| `no-headings.csv` | Four people and no headings, so "The first row has headings" starts unticked and Test Riley Chen is imported too |
| `one-person.csv` | One person and no headings, which imports as one person |
| `five-thousand-people.csv` | 5,000 people in 40 orgs, to watch the progress bar and try Stop |
| `contact-cards.vcf` | Contact cards in versions 2.1, 3.0 and 4.0, as Contacts.app and others write them: a company's own card and two of its people, a photo, quoted-printable text with an accent, a damaged card, and a card with the same email as another |
| `second-file.vcf` | One more card, to try importing two files at once |
| `email-to-one-person.eml` | An email with an accent in its subject, Windows line endings and an attachment. Import `no-headings.csv` first, so Test Riley Chen is in Roster |
| `email-to-a-group.eml` | An email laid out another way: a group, a name with a comma, a subject on two lines, the same address twice, and someone who isn't in Roster |
| `email-with-questions.eml` | An email Roster has to ask about: someone new whose last name comes first, another name at Test Riley Chen's address, a time zone Roster doesn't know, and Test Casey Park, who can be archived first |
| `problems/` | Files Roster turns away, each with a message that says what to do. `not-cards.vcf` is a spreadsheet with a card's name |
