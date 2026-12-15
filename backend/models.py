from sqlalchemy import Column, Integer, String, Text, Float, ForeignKey
from database import Base


class StaffSession(Base):
    __tablename__ = "staff_sessions"

    id = Column(Integer, primary_key=True, index=True)
    staff_id = Column(String)
    organization = Column(String)
    role = Column(String)
    unit = Column(String)
    shift = Column(String)
    background = Column(Text)
    profile_summary = Column(Text)


class Resume(Base):
    __tablename__ = "resumes"

    id = Column(Integer, primary_key=True, index=True)
    staff_session_id = Column(Integer, ForeignKey("staff_sessions.id"))
    filename = Column(String)
    file_path = Column(String)
    extracted_text = Column(Text)


class Questionnaire(Base):
    __tablename__ = "questionnaires"

    id = Column(Integer, primary_key=True, index=True)
    questionnaire_id = Column(String)
    staff_session_id = Column(Integer)
    used_theories = Column(Text)


class QuestionItem(Base):
    __tablename__ = "question_items"

    id = Column(Integer, primary_key=True, index=True)
    questionnaire_id = Column(String)
    question_number = Column(Integer)
    text = Column(Text)
    theory = Column(String)
    domain = Column(String)
    scale_type = Column(String)
    polarity = Column(String)


class Response(Base):
    __tablename__ = "responses"

    id = Column(Integer, primary_key=True, index=True)
    questionnaire_id = Column(String)
    question_id = Column(Integer)
    answer = Column(Integer)


class Result(Base):
    __tablename__ = "results"

    id = Column(Integer, primary_key=True, index=True)
    questionnaire_id = Column(String)
    ai_scores = Column(Text)
    ai_risk_color = Column(String)
    ai_risk_percent = Column(Float)
    ai_explanation = Column(Text)