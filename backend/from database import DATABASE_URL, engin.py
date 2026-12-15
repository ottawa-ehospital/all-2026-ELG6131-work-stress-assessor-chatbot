from database import DATABASE_URL, engine, SessionLocal
from sqlalchemy import inspect
from models import StaffSession, Questionnaire, QuestionItem, Response, Result

print("DATABASE_URL:", DATABASE_URL)

inspector = inspect(engine)
print("Tables:", inspector.get_table_names())

db = SessionLocal()

print("Staff sessions:", db.query(StaffSession).count())
print("Questionnaires:", db.query(Questionnaire).count())
print("Question items:", db.query(QuestionItem).count())
print("Responses:", db.query(Response).count())
print("Results:", db.query(Result).count())

db.close()