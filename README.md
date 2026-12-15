# all-2026-ELG6131-work-stress-assessor-chatbot
Iman Nikkhouyshirazi
# Work-Stress Assessor Chatbot

**Author:** Iman Nikkhouyshirazi
**Course:** ELG6131, University of Ottawa, 2026

A two-step work-stress screening chatbot. Step 1 (General Stress Assessor) asks 11 to 15 questions
from the Perceived Stress Scale (PSS-4) and the ILO-WHO Work Stress Scale, and adds follow-up
questions only for areas the user flags. Step 2 offers three expert questionnaires (Relationships,Work tasks, Organization) built from the HSE Management Standards Indicator Tool and the Effort-Reward Imbalance questionnaire. All questions come word for word from published instruments, scoring uses fixed rules, and the app produces a downloadable PDF report.
It is a screening demo, not a diagnostic tool.
## Project structure
- `Frontend/` – Flutter web app (questionnaires, scoring, results, PDF report)
  - `assets/part1.json`, `assets/part2.json` – question bank
  - `lib/part1.dart`, `lib/expert.dart`, `lib/report.dart` – Step 1, Step 2 and report logic
  - `test/` – unit tests
- `backend/` – backend of the original AI screening system; not used by the Work-Stress Assessor
## How to run
### Requirements
- Flutter SDK (with Chrome)
### Frontend
    cd Frontend
    flutter pub get
    flutter run -d chrome
### Run the tests
    cd Frontend
    flutter test
The Work-Stress Assessor runs entirely in the Flutter app; no backend or API key is needed.