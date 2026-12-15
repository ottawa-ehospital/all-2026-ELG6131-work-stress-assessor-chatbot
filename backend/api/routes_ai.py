# backend/api/routes_ai.py
import io
import json
import os
import re
import uuid
from typing import Any, Dict, List, Optional, Literal, Tuple

from fastapi import APIRouter, HTTPException, Query
from fastapi.responses import StreamingResponse
from pydantic import BaseModel, Field, ValidationError

from reportlab.lib.pagesizes import letter
from reportlab.pdfgen import canvas

from sqlalchemy.orm import Session
from database import SessionLocal
from models import StaffSession, Questionnaire, QuestionItem, Response, Result

router = APIRouter(prefix="/api", tags=["api"])

RiskColor = Literal["green", "yellow", "orange", "red"]

DOMAIN_KEYS: Tuple[str, ...] = ("anxiety", "mood", "info", "coping", "safety")

PROMPT_VERSION = "openai_staff_dynamic_v2_clean_scoring"
DEFAULT_MODEL = os.getenv("OPENAI_MODEL", "gpt-4o-mini")

_Q_STORE: Dict[str, List[Dict[str, Any]]] = {}
_Q_META: Dict[str, Dict[str, Any]] = {}

DISCLAIMER = (
    "Note: This is a non-diagnostic psychological screening explanation. "
    "It does not diagnose conditions or provide treatment decisions. "
    "If you feel overwhelmed or unsafe, consider contacting a trusted professional or your organization’s support resources."
)

ALLOWED_THEORY_POOL: List[str] = [
    "CBT",
    "StressCoping",
    "InfoNeed",
    "PsychologicalSafety",
    "JobDemandsResources",
    "MaslachBurnout",
    "EffortRewardImbalance",
    "RoleAmbiguityConflict",
    "HumanFactorsSafetyCulture",
    "WorkEngagement",
    "EmotionRegulation",
    "PerceivedOrganizationalSupport",
    "MoralDistress",
    "CompassionFatigue",
    "DecisionFatigueCognitiveLoad",
    "SelfDeterminationTheory",
]

ScaleType = Literal["frequency", "agreement", "impact", "clarity", "support"]
Polarity = Literal["higher_is_worse", "higher_is_better"]


class QuestionnaireItem(BaseModel):
    id: int
    text: str
    theory: str
    domain: Literal["anxiety", "mood", "info", "coping", "safety"]
    scale_type: ScaleType
    polarity: Polarity
    scale: Literal["intensity"] = "intensity"


class QuestionnaireResponse(BaseModel):
    questionnaire_id: str
    questions: List[QuestionnaireItem]
    organization: Optional[str] = None
    role: Optional[str] = None
    used_theories: List[str] = []
    total_questions: int = 0


class SubmitAnswer(BaseModel):
    question_id: int
    answer: int


class SubmitPayload(BaseModel):
    mrn: Optional[str] = None
    surgery: Optional[str] = None

    organization: Optional[str] = None
    role: Optional[str] = None
    unit: Optional[str] = None
    shift: Optional[str] = None
    background: Optional[str] = None

    questionnaire_id: str
    responses: List[SubmitAnswer]


class OpenAIInterpretationResult(BaseModel):
    ai_risk_color: RiskColor
    ai_risk_percent: float
    ai_explanation: str
    ai_key_signals: List[str]
    ai_followup_questions: List[str]


class SubmitResponse(BaseModel):
    mrn: str
    surgery: Optional[str] = None

    organization: Optional[str] = None
    role: Optional[str] = None
    unit: Optional[str] = None
    shift: Optional[str] = None

    questionnaire_id: str

    ai_scores: Dict[str, int]
    ai_risk_color: RiskColor
    ai_risk_percent: float
    ai_explanation: str
    ai_key_signals: List[str]
    ai_followup_questions: List[str]
    disclaimer: str
    used_theories: List[str]
    model: str
    prompt_version: str


class ContextItem(BaseModel):
    id: Optional[int] = None
    theory: Optional[str] = None
    question: str
    answer: Optional[int] = None


class AIChatRequest(BaseModel):
    mrn: Optional[str] = None
    surgery: Optional[str] = None

    organization: Optional[str] = None
    role: Optional[str] = None
    unit: Optional[str] = None
    shift: Optional[str] = None
    background: Optional[str] = None

    message: str = Field(..., min_length=1)
    context: Optional[Dict[str, Any]] = None
    history: Optional[List[Dict[str, str]]] = None


class AIChatResponse(BaseModel):
    answer: str
    disclaimer: str
    used_theories: List[str]
    model: str
    prompt_version: str


class PDFPayload(BaseModel):
    mrn: str
    surgery: Optional[str] = None

    organization: Optional[str] = None
    role: Optional[str] = None
    unit: Optional[str] = None
    shift: Optional[str] = None

    ai_scores: Dict[str, Any] = {}
    ai_risk_color: str = "yellow"
    ai_risk_percent: float = 0.0
    ai_explanation: str = ""
    ai_key_signals: List[str] = []
    used_theories: List[str] = []

    questions: List[Dict[str, Any]] = []
    responses: Dict[str, Any] = {}

    conversation: Optional[List[Dict[str, Any]]] = None


def _json_from_text(text: str) -> Optional[dict]:
    try:
        return json.loads(text)
    except Exception:
        pass

    match = re.search(r"\{.*\}", text, flags=re.DOTALL)
    if not match:
        return None
    blob = match.group(0)
    try:
        return json.loads(blob)
    except Exception:
        return None


def _call_openai(messages: List[Dict[str, str]]) -> str:
    api_key = os.getenv("GROQ_API_KEY")
    if not api_key:
        raise HTTPException(status_code=500, detail="GROQ_API_KEY missing")

    try:
        from openai import OpenAI
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"OpenAI package import failed: {repr(e)}")

    client = OpenAI(
        api_key=api_key,
        base_url="https://api.groq.com/openai/v1",
    )

    try:
        resp = client.chat.completions.create(
            model="openai/gpt-oss-20b",
            messages=messages,
            temperature=0.2,
            max_completion_tokens=4096,
            reasoning_effort="low",
        )
        return resp.choices[0].message.content or ""
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"Groq call failed: {repr(e)}")


def _safe_extract_items(context: Optional[Dict[str, Any]]) -> List[ContextItem]:
    if not context or not isinstance(context, dict):
        return []
    raw_items = context.get("items")
    if not isinstance(raw_items, list):
        return []
    items: List[ContextItem] = []
    for it in raw_items:
        if not isinstance(it, dict):
            continue
        try:
            items.append(ContextItem(**it))
        except Exception:
            continue
    return items


def _extract_chat_controls(message: str) -> Tuple[Dict[str, str], str]:
    controls: Dict[str, str] = {}
    clean = message or ""

    pattern = re.compile(r"\[\[(\w+):([^\]]*)\]\]")
    matches = pattern.findall(clean)

    for key, value in matches:
        controls[key.strip().upper()] = value.strip()

    clean = pattern.sub("", clean).strip()
    return controls, clean


def _coerce_interpretation_json(raw: dict) -> dict:
    out = dict(raw)

    if isinstance(out.get("ai_explanation"), dict):
        d = out["ai_explanation"]
        out["ai_explanation"] = " ".join(str(v) for v in d.values())

    if isinstance(out.get("ai_key_signals"), str):
        out["ai_key_signals"] = [out["ai_key_signals"]]

    if isinstance(out.get("ai_followup_questions"), str):
        out["ai_followup_questions"] = [out["ai_followup_questions"]]

    ks = out.get("ai_key_signals") or []
    if isinstance(ks, list):
        ks = [str(x).strip() for x in ks if str(x).strip()]
        while len(ks) < 3:
            ks.append("Signal needs clarification from the staff member.")
        out["ai_key_signals"] = ks[:5]

    fq = out.get("ai_followup_questions") or []
    if isinstance(fq, list):
        fq = [str(x).strip() for x in fq if str(x).strip()]
        while len(fq) < 2:
            fq.append("What feels like the biggest stressor in your role right now?")
        out["ai_followup_questions"] = fq[:3]

    if not str(out.get("ai_explanation", "")).strip():
        out["ai_explanation"] = (
            "Based on your responses, there are some areas worth paying attention to. "
            "Consider discussing support options if needed."
        )

    return out


def _domain_question_counts(questions: List[Dict[str, Any]]) -> Dict[str, int]:
    counts = {k: 0 for k in DOMAIN_KEYS}
    for q in questions:
        d = str(q.get("domain", "")).strip()
        if d in counts:
            counts[d] += 1
    return counts


def _validate_ai_scores_dynamic(ai_scores: Dict[str, int], questions: List[Dict[str, Any]]):
    missing = [k for k in DOMAIN_KEYS if k not in ai_scores]
    extra = [k for k in ai_scores.keys() if k not in DOMAIN_KEYS]
    if missing:
        raise HTTPException(status_code=500, detail=f"ai_scores missing keys: {missing}")
    if extra:
        raise HTTPException(status_code=500, detail=f"ai_scores has unexpected keys: {extra}")

    counts = _domain_question_counts(questions)
    for k in DOMAIN_KEYS:
        v = ai_scores.get(k)
        if not isinstance(v, int):
            raise HTTPException(status_code=500, detail=f"ai_scores['{k}'] must be int")
        max_k = 4 * int(counts.get(k, 0))
        if max_k == 0:
            if v != 0:
                raise HTTPException(
                    status_code=500,
                    detail=f"ai_scores['{k}'] must be 0 because there were 0 questions in this domain",
                )
        else:
            if v < 0 or v > max_k:
                raise HTTPException(status_code=500, detail=f"ai_scores['{k}'] out of range 0..{max_k}: {v}")


def _apply_polarity(answer_0_4: int, polarity: str) -> int:
    a = int(answer_0_4)
    if a < 0:
        a = 0
    if a > 4:
        a = 4
    pol = str(polarity or "higher_is_worse").strip()
    if pol == "higher_is_better":
        return 4 - a
    return a


def _compute_domain_scores(questions: List[Dict[str, Any]], by_qid: Dict[int, int]) -> Dict[str, int]:
    scores = {k: 0 for k in DOMAIN_KEYS}
    for q in questions:
        qid = int(q.get("id"))
        dom = str(q.get("domain", "")).strip()
        if dom not in scores:
            continue
        if qid not in by_qid:
            raise HTTPException(status_code=422, detail=f"Missing answer for question {qid}")
        ans = int(by_qid[qid])
        pol = str(q.get("polarity", "higher_is_worse"))
        adj = _apply_polarity(ans, pol)
        scores[dom] += adj
    return scores


def _build_profile_summary(
    organization: str,
    role: str,
    unit: Optional[str],
    shift: Optional[str],
    background: Optional[str],
) -> str:
    bg = (background or "").strip()
    if not bg:
        return ""

    system = (
        "You are creating a structured professional profile summary for a NON-diagnostic staff psychological screening system.\n"
        "Infer work context intelligently from the user's resume/background.\n"
        "Do NOT diagnose. Do NOT mention medical treatment.\n"
        "Return STRICT JSON only with these keys:\n"
        "{\n"
        '  "experience_level": "...",\n'
        '  "work_setting": "...",\n'
        '  "responsibility_level": "...",\n'
        '  "people_management": "...",\n'
        '  "technical_load": "...",\n'
        '  "communication_load": "...",\n'
        '  "decision_pressure": "...",\n'
        '  "safety_criticality": "...",\n'
        '  "likely_stress_contexts": ["...", "..."],\n'
        '  "support_context": "..."\n'
        "}\n"
    )

    user = (
        f"Organization: {organization}\n"
        f"Role: {role}\n"
        f"Unit/Department: {unit or 'not specified'}\n"
        f"Shift/Work pattern: {shift or 'not specified'}\n"
        f"Resume/Background:\n{bg}\n"
    )

    text = _call_openai([{"role": "system", "content": system}, {"role": "user", "content": user}])
    parsed = _json_from_text(text)
    if not parsed:
        return bg[:1200]

    try:
        return json.dumps(parsed, ensure_ascii=False)
    except Exception:
        return bg[:1200]


def _save_questionnaire_to_db(
    db: Session,
    questionnaire_id: str,
    staff_id: Optional[str],
    organization: str,
    role: str,
    unit: Optional[str],
    shift: Optional[str],
    used_theories: List[str],
    questions: List[QuestionnaireItem],
    background: Optional[str],
    profile_summary: Optional[str],
):
    staff_session = StaffSession(
        staff_id=staff_id,
        organization=organization,
        role=role,
        unit=unit,
        shift=shift,
        background=background,
        profile_summary=profile_summary,
    )
    db.add(staff_session)
    db.commit()
    db.refresh(staff_session)

    questionnaire = Questionnaire(
        questionnaire_id=questionnaire_id,
        staff_session_id=staff_session.id,
        used_theories=json.dumps(used_theories),
    )
    db.add(questionnaire)
    db.commit()

    for q in questions:
        db.add(
            QuestionItem(
                questionnaire_id=questionnaire_id,
                question_number=q.id,
                text=q.text,
                theory=q.theory,
                domain=q.domain,
                scale_type=q.scale_type,
                polarity=q.polarity,
            )
        )
    db.commit()


def _save_submit_to_db(
    db: Session,
    questionnaire_id: str,
    responses: List[SubmitAnswer],
    computed_scores: Dict[str, int],
    parsed: OpenAIInterpretationResult,
):
    for r in responses:
        db.add(
            Response(
                questionnaire_id=questionnaire_id,
                question_id=r.question_id,
                answer=r.answer,
            )
        )

    db.add(
        Result(
            questionnaire_id=questionnaire_id,
            ai_scores=json.dumps(computed_scores),
            ai_risk_color=parsed.ai_risk_color,
            ai_risk_percent=float(parsed.ai_risk_percent),
            ai_explanation=parsed.ai_explanation,
        )
    )
    db.commit()


def _openai_theory_planner(
    organization: str,
    role: str,
    unit: Optional[str],
    shift: Optional[str],
    background: Optional[str] = None,
    profile_summary: Optional[str] = None,
) -> Dict[str, Any]:
    allowed = ", ".join(ALLOWED_THEORY_POOL)

    system = (
        "You are designing a NON-diagnostic psychological screening questionnaire for STAFF members in organizations.\n"
        "Your job is to SELECT the most appropriate psychological theories/frameworks for the given organization + role, "
        "and decide how many questions are needed.\n\n"
        "You MUST choose theories ONLY from this allowed list:\n"
        f"{allowed}\n\n"
        "Use the structured profile summary intelligently as work-context evidence. "
        "Do not simply repeat resume words.\n\n"
        "Return ONLY valid JSON with this exact shape:\n"
        "{\n"
        '  "selected_theories": [\n'
        '     {"name":"CBT","weight":0.15,"questions":6,"domain_focus":["anxiety","coping"]},\n'
        "     ...\n"
        "  ],\n"
        '  "total_questions": 30,\n'
        '  "rationale_short": "1-2 sentences."\n'
        "}\n\n"
        "Rules:\n"
        "- selected_theories length: 5 to 10\n"
        "- weights must be decimals and sum approximately to 1.0\n"
        "- questions per theory must be integers >= 3\n"
        "- total_questions must equal the sum of questions across selected_theories\n"
        "- domain_focus items must be from: anxiety,mood,info,coping,safety\n"
        "- Keep total_questions typically between 25 and 60 (only go outside if truly necessary).\n"
        "- Avoid clinical diagnosis or medical treatment.\n"
    )

    user = (
        f"Organization: {organization}\n"
        f"Role: {role}\n"
        f"Unit/Department: {unit or 'not specified'}\n"
        f"Shift/Work pattern: {shift or 'not specified'}\n"
        f"Professional background provided: {'yes' if background else 'no'}\n"
        f"Structured profile summary: {profile_summary or 'not available'}\n"
    )

    text = _call_openai([{"role": "system", "content": system}, {"role": "user", "content": user}])
    parsed = _json_from_text(text)
    if not parsed or "selected_theories" not in parsed or "total_questions" not in parsed:
        raise HTTPException(status_code=500, detail="OpenAI planner returned invalid JSON")

    theories = parsed.get("selected_theories")
    if not isinstance(theories, list) or not (5 <= len(theories) <= 10):
        raise HTTPException(status_code=500, detail="OpenAI planner: selected_theories must have 5..10 items")

    cleaned = []
    total_q = 0
    for t in theories:
        if not isinstance(t, dict):
            continue
        name = str(t.get("name", "")).strip()
        if name not in ALLOWED_THEORY_POOL:
            raise HTTPException(status_code=500, detail=f"OpenAI planner chose non-allowed theory: {name}")
        qn = int(t.get("questions") or 0)
        if qn < 3:
            raise HTTPException(status_code=500, detail=f"OpenAI planner questions too small for {name}")
        total_q += qn
        cleaned.append(
            {
                "name": name,
                "weight": float(t.get("weight") or 0.0),
                "questions": qn,
                "domain_focus": t.get("domain_focus") or [],
            }
        )

    if int(parsed.get("total_questions") or 0) != total_q:
        parsed["total_questions"] = total_q
    parsed["selected_theories"] = cleaned

    if not (15 <= total_q <= 80):
        parsed["total_questions"] = max(15, min(80, total_q))

    return parsed


def _openai_generate_questions(
    organization: str,
    role: str,
    unit: Optional[str],
    shift: Optional[str],
    plan: Dict[str, Any],
    background: Optional[str] = None,
    profile_summary: Optional[str] = None,
) -> Dict[str, Any]:
    allowed = ", ".join(ALLOWED_THEORY_POOL)

    system = (
        "You generate a NON-diagnostic psychological screening questionnaire for STAFF members.\n"
        "You will be given a theory plan that includes selected theories and how many questions per theory.\n\n"
        "Use the structured professional profile intelligently to adapt question relevance, pressure level, work context, "
        "responsibility burden, and likely stress exposures. Do not simply repeat resume words.\n\n"
        "You MUST follow these rules:\n"
        f"- You may ONLY use theories from this allowed list: {allowed}\n"
        "- Use the EXACT theory names given in the plan.\n"
        "- Domains MUST be one of: anxiety,mood,info,coping,safety\n\n"
        "Answer input is ALWAYS 0..4, but you must provide two extra fields per question:\n"
        "- scale_type: one of frequency/agreement/impact/clarity/support\n"
        "- polarity: one of higher_is_worse/higher_is_better\n\n"
        "Guidance:\n"
        "- If the statement describes a negative symptom/risk (more is worse), use polarity=higher_is_worse.\n"
        "- If the statement describes a protective factor (more is better), use polarity=higher_is_better.\n"
        "- Pick the most natural scale_type for the wording (e.g., support -> support, clarity -> clarity, frequency -> frequency).\n\n"
        "Return ONLY valid JSON with this exact shape:\n"
        "{\n"
        '  "questions":[\n'
        '    {"id":1,"text":"...","theory":"CBT","domain":"anxiety","scale_type":"frequency","polarity":"higher_is_worse","scale":"intensity"},\n'
        "    ...\n"
        "  ]\n"
        "}\n\n"
        "Constraints:\n"
        "- Total number of questions must equal plan.total_questions.\n"
        "- For each theory, generate exactly plan.selected_theories[i].questions questions.\n"
        "- Keep questions relevant to the role and organization, in simple language.\n"
        "- Avoid repeating the exact same starter phrase in every question.\n"
        "- No diagnosis, no treatment instructions, no medication advice.\n"
    )

    user = (
        f"Organization: {organization}\n"
        f"Role: {role}\n"
        f"Unit/Department: {unit or 'not specified'}\n"
        f"Shift/Work pattern: {shift or 'not specified'}\n"
        f"Professional background provided: {'yes' if background else 'no'}\n"
        f"Structured profile summary: {profile_summary or 'not available'}\n\n"
        f"Theory plan JSON:\n{json.dumps(plan, ensure_ascii=False)}\n"
    )

    text = _call_openai([{"role": "system", "content": system}, {"role": "user", "content": user}])

    print("GROQ QUESTION RESPONSE:", repr(text[:2000]), flush=True)

    parsed = _json_from_text(text)
    if not parsed or "questions" not in parsed or not isinstance(parsed["questions"], list):
      raise HTTPException(status_code=500, detail="OpenAI question JSON invalid (missing questions list)")
    return parsed


@router.get("/questionnaire", response_model=QuestionnaireResponse)
def get_questionnaire(
    organization: str = Query(..., min_length=2),
    role: str = Query(..., min_length=2),
    unit: Optional[str] = Query(default=None),
    shift: Optional[str] = Query(default=None),
    background: Optional[str] = Query(default=None),
    mrn: Optional[str] = Query(default=None),
    surgery: Optional[str] = Query(default=None),
):
    profile_summary = _build_profile_summary(
        organization=organization,
        role=role,
        unit=unit,
        shift=shift,
        background=background,
    )

    plan = _openai_theory_planner(
        organization=organization,
        role=role,
        unit=unit,
        shift=shift,
        background=background,
        profile_summary=profile_summary,
    )

    q_json = _openai_generate_questions(
        organization=organization,
        role=role,
        unit=unit,
        shift=shift,
        plan=plan,
        background=background,
        profile_summary=profile_summary,
    )

    qs: List[QuestionnaireItem] = []
    for i, q in enumerate(q_json["questions"], start=1):
        try:
            q = dict(q)
            q["id"] = int(q.get("id") or i)

            th = str(q.get("theory", "")).strip()
            if th not in ALLOWED_THEORY_POOL:
                raise HTTPException(status_code=500, detail=f"OpenAI produced non-allowed theory in questions: {th}")

            st = str(q.get("scale_type") or "").strip().lower()
            if st not in ("frequency", "agreement", "impact", "clarity", "support"):
                q["scale_type"] = "frequency"
            pol = str(q.get("polarity") or "").strip().lower()
            if pol not in ("higher_is_worse", "higher_is_better"):
                q["polarity"] = "higher_is_worse"

            qs.append(QuestionnaireItem(**q))
        except HTTPException:
            raise
        except Exception:
            raise HTTPException(status_code=500, detail="OpenAI question JSON invalid (bad item)")

    if len(qs) < 10:
        raise HTTPException(status_code=500, detail=f"OpenAI produced too few questions: {len(qs)}")
    if len(qs) > 80:
        raise HTTPException(status_code=500, detail=f"OpenAI produced too many questions: {len(qs)}")

    plan["total_questions"] = len(qs)

    qid = uuid.uuid4().hex
    _Q_STORE[qid] = [q.model_dump() for q in qs]

    used_theories = [t["name"] for t in (plan.get("selected_theories") or []) if isinstance(t, dict) and t.get("name")]
    _Q_META[qid] = {
        "mrn": mrn,
        "organization": organization,
        "role": role,
        "unit": unit,
        "shift": shift,
        "background": background,
        "profile_summary": profile_summary,
        "plan": plan,
        "used_theories": used_theories,
    }

    db = SessionLocal()
    try:
        _save_questionnaire_to_db(
            db=db,
            questionnaire_id=qid,
            staff_id=mrn,
            organization=organization,
            role=role,
            unit=unit,
            shift=shift,
            used_theories=used_theories,
            questions=qs,
            background=background,
            profile_summary=profile_summary,
        )
    finally:
        db.close()

    return QuestionnaireResponse(
        questionnaire_id=qid,
        questions=qs,
        organization=organization,
        role=role,
        used_theories=used_theories,
        total_questions=len(qs),
    )


@router.post("/submit", response_model=SubmitResponse)
def submit(payload: SubmitPayload):
    if payload.questionnaire_id not in _Q_STORE:
        raise HTTPException(status_code=400, detail="Invalid questionnaire_id")

    questions = _Q_STORE[payload.questionnaire_id]
    meta = _Q_META.get(payload.questionnaire_id, {})
    used_theories = meta.get("used_theories") or []

    db = SessionLocal()
    try:
        questionnaire_row = db.query(Questionnaire).filter(
            Questionnaire.questionnaire_id == payload.questionnaire_id
        ).first()
        if questionnaire_row:
            session_row = db.query(StaffSession).filter(
                StaffSession.id == questionnaire_row.staff_session_id
            ).first()
            if session_row:
                if payload.mrn and not session_row.staff_id:
                    session_row.staff_id = payload.mrn
                if payload.organization:
                    session_row.organization = payload.organization
                if payload.role:
                    session_row.role = payload.role
                if payload.unit:
                    session_row.unit = payload.unit
                if payload.shift:
                    session_row.shift = payload.shift
                if payload.background:
                    session_row.background = payload.background
                db.commit()
                db.refresh(session_row)
                profile_summary = session_row.profile_summary or ""
            else:
                profile_summary = ""
        else:
            profile_summary = ""

        by_qid = {int(x.question_id): int(x.answer) for x in payload.responses}

        computed_scores = _compute_domain_scores(questions, by_qid)
        _validate_ai_scores_dynamic(computed_scores, questions)

        evidence_lines = []
        for q in questions:
            qid = int(q["id"])
            a = by_qid.get(qid, None)
            if a is None:
                raise HTTPException(status_code=422, detail=f"Missing answer for question {qid}")
            evidence_lines.append(
                f"- [{q.get('theory')}/{q.get('domain')}] {q.get('text')} => answer={a} "
                f"(scale_type={q.get('scale_type')}, polarity={q.get('polarity')}, input=0..4)"
            )
        evidence = "\n".join(evidence_lines)

        system = (
            "You are a STAFF psychological screening assistant (NON-diagnostic).\n"
            "Do NOT diagnose and do NOT give treatment instructions.\n\n"
            "You will be given:\n"
            "- the questionnaire items + answers\n"
            "- computed domain scores (already polarity-corrected)\n"
            "- an optional structured professional profile summary\n\n"
            "Use the structured profile summary intelligently to interpret work context, responsibility level, likely stress exposure, "
            "and communication/decision burden. Do not simply repeat resume words.\n\n"
            "Return STRICT JSON ONLY with exactly these keys:\n"
            "ai_risk_color, ai_risk_percent, ai_explanation, ai_key_signals, ai_followup_questions\n\n"
            "Rules:\n"
            "- ai_risk_color in {green,yellow,orange,red}\n"
            "- ai_risk_percent 0..100\n"
            "- ai_key_signals: 3..5 short strings\n"
            "- ai_followup_questions: 2..3 short staff-facing questions\n"
            "- ai_explanation: ONE string, 6-10 sentences, staff-facing, practical, role-aware.\n"
        )

        user = (
            f"Staff ID (optional): {payload.mrn or meta.get('mrn') or 'N/A'}\n"
            f"Organization: {payload.organization or meta.get('organization') or 'not specified'}\n"
            f"Role: {payload.role or meta.get('role') or 'not specified'}\n"
            f"Unit/Department: {payload.unit or meta.get('unit') or 'not specified'}\n"
            f"Shift/Work pattern: {payload.shift or meta.get('shift') or 'not specified'}\n"
            f"Structured profile summary: {profile_summary or 'not available'}\n"
            f"Used theories (chosen by AI): {', '.join(used_theories) if used_theories else 'not available'}\n\n"
            f"Computed domain scores (polarity-corrected, higher means more signal): {json.dumps(computed_scores)}\n\n"
            "Questionnaire evidence:\n"
            f"{evidence}\n"
        )

        text = _call_openai([{"role": "system", "content": system}, {"role": "user", "content": user}])
        raw = _json_from_text(text)
        if raw is None:
            raise HTTPException(status_code=500, detail="OpenAI interpretation returned non-JSON")

        raw = _coerce_interpretation_json(raw)

        try:
            parsed = OpenAIInterpretationResult(**raw)
        except (ValidationError, ValueError) as e:
            raise HTTPException(status_code=500, detail=f"OpenAI interpretation JSON invalid: {str(e)}")

        if not (0.0 <= float(parsed.ai_risk_percent) <= 100.0):
            raise HTTPException(status_code=500, detail=f"ai_risk_percent out of range 0..100: {parsed.ai_risk_percent}")

        if not (3 <= len(parsed.ai_key_signals) <= 5):
            raise HTTPException(status_code=500, detail="ai_key_signals must have 3..5 items")
        if not (2 <= len(parsed.ai_followup_questions) <= 3):
            raise HTTPException(status_code=500, detail="ai_followup_questions must have 2..3 items")

        _save_submit_to_db(
            db=db,
            questionnaire_id=payload.questionnaire_id,
            responses=payload.responses,
            computed_scores=computed_scores,
            parsed=parsed,
        )

        return SubmitResponse(
            mrn=payload.mrn or meta.get("mrn") or "UNKNOWN",
            surgery=payload.surgery,
            organization=payload.organization or meta.get("organization"),
            role=payload.role or meta.get("role"),
            unit=payload.unit or meta.get("unit"),
            shift=payload.shift or meta.get("shift"),
            questionnaire_id=payload.questionnaire_id,
            ai_scores=computed_scores,
            ai_risk_color=parsed.ai_risk_color,
            ai_risk_percent=float(parsed.ai_risk_percent),
            ai_explanation=parsed.ai_explanation,
            ai_key_signals=parsed.ai_key_signals,
            ai_followup_questions=parsed.ai_followup_questions,
            disclaimer=DISCLAIMER,
            used_theories=used_theories or [],
            model=DEFAULT_MODEL,
            prompt_version=PROMPT_VERSION,
        )
    finally:
        db.close()


@router.post("/ai/chat", response_model=AIChatResponse)
def ai_chat(payload: AIChatRequest):
    raw_message = payload.message.strip()
    controls, user_message = _extract_chat_controls(raw_message)

    mode = controls.get("MODE", "GUIDED").upper()
    risk = controls.get("RISK", "yellow").lower()

    try:
        followup_target = int(controls.get("FOLLOWUP_TARGET", "5"))
    except Exception:
        followup_target = 5

    try:
        followup_count = int(controls.get("FOLLOWUP_COUNT", "0"))
    except Exception:
        followup_count = 0

    try:
        useful_count = int(controls.get("USEFUL_COUNT", "0"))
    except Exception:
        useful_count = 0

    items = _safe_extract_items(payload.context)
    history = payload.history or []

    evidence_lines = []
    for it in items[:40]:
        evidence_lines.append(f"- [{it.theory}] {it.question} => {it.answer} (input=0..4)")
    evidence = "\n".join(evidence_lines) if evidence_lines else "(no questionnaire items provided)"

    used_theories = []
    if payload.context and isinstance(payload.context, dict):
        ut = payload.context.get("used_theories")
        if isinstance(ut, list):
            used_theories = [str(x).strip() for x in ut if str(x).strip()]

    profile_context = (
        f"Organization: {payload.organization or 'not specified'}\n"
        f"Role: {payload.role or 'not specified'}\n"
        f"Unit/Department: {payload.unit or 'not specified'}\n"
        f"Shift: {payload.shift or 'not specified'}\n"
        f"Background: {payload.background or 'not provided'}\n"
        f"Risk color: {risk}\n"
        f"Guided follow-up target: {followup_target}\n"
        f"Guided follow-ups already asked: {followup_count}\n"
        f"Useful answers collected so far: {useful_count}\n"
        f"Questionnaire:\n{evidence}\n"
    )

    base_guardrails = (
        "You are a STAFF psychological screening assistant (NON-diagnostic).\n"
        "Tone: supportive, practical, calm, and role-aware.\n"
        "Do NOT diagnose. Do NOT provide medication advice or treatment plans.\n"
        "Use the questionnaire, answers, risk result, domain scores, and work context intelligently.\n"
        "Do not repeat resume text mechanically.\n"
        "Do not anchor too heavily on only the last one or two follow-up turns.\n"
        "Keep a broad view of the overall screening, and use the guided conversation only as extra clarification.\n"
    )

    theories_note = (
        f"\nTheories used for this questionnaire (chosen earlier): {', '.join(used_theories)}\n"
        if used_theories else ""
    )

    if mode == "START_GUIDED":
        system = (
            base_guardrails
            + theories_note
            + "The conversation is just starting.\n"
              "Begin with a brief acknowledgement of the original screening summary in 2-4 sentences.\n"
              "Then ask exactly ONE focused follow-up question.\n"
              "Choose a meaningful area from the original overall screening, not a random minor detail.\n"
              "Do NOT ask multiple questions.\n"
              "Do NOT tell the user to ask something first.\n"
        )
        final_user_prompt = "Begin the guided follow-up conversation now."

    elif mode == "GUIDED":
        system = (
            base_guardrails
            + theories_note
            + "You are in the guided follow-up phase.\n"
              "The user just answered a previous follow-up.\n"
              "If the answer is short or vague, ask one clearer follow-up.\n"
              "If the answer is informative, briefly reflect it in 1-2 sentences and then ask exactly ONE next follow-up question.\n"
              "Important: maintain topic diversity across the conversation.\n"
              "Do NOT keep drilling the same narrow issue repeatedly unless the user's responses strongly justify it.\n"
              "Prefer broad coverage of the most important overall themes from the original screening.\n"
              "Do NOT ask more than one question.\n"
              "End with exactly one follow-up question.\n"
        )
        final_user_prompt = user_message or "Continue the guided follow-up."

    elif mode == "CLOSING":
        system = (
            base_guardrails
            + theories_note
            + "You now have enough information from the guided phase.\n"
              "Move into closing mode.\n"
              "If the user asked something specific, answer it briefly.\n"
              "Then say that you now have enough context for a practical wrap-up.\n"
              "Invite the user to either ask anything else or end the conversation.\n"
              "Do NOT ask a new assessment question.\n"
              "Do NOT re-open a long questioning loop.\n"
        )
        final_user_prompt = user_message or "Move into closing mode now."

    elif mode == "FINAL_GUIDANCE":
        system = (
            base_guardrails
            + theories_note
            + "The user has chosen to end the conversation.\n"
              "Provide the final supportive wrap-up now.\n"
              "This final wrap-up MUST integrate:\n"
              "1. the original screening findings first,\n"
              "2. then any useful clarifications from the guided conversation.\n"
              "Do NOT over-focus on only the last follow-up topic.\n"
              "Give a broad, useful synthesis of the overall picture.\n"
              "Then provide 3 to 5 practical supportive exercises, coping strategies, or reflection prompts.\n"
              "Do NOT diagnose.\n"
              "Do NOT ask another question.\n"
              "Do NOT make it shallow or generic.\n"
        )
        final_user_prompt = user_message or "Provide the final supportive wrap-up."

    else:
        system = base_guardrails + theories_note
        final_user_prompt = user_message or "Respond naturally."

    convo: List[Dict[str, str]] = []
    convo.append({"role": "system", "content": system})
    convo.append({"role": "user", "content": profile_context})

    for h in history[-14:]:
        role = h.get("role", "")
        content = h.get("content", "")
        if role in ("user", "assistant") and content:
            convo.append({"role": role, "content": content})

    convo.append({"role": "user", "content": final_user_prompt})

    answer = _call_openai(convo)

    return AIChatResponse(
        answer=answer.strip(),
        disclaimer=DISCLAIMER,
        used_theories=used_theories or [],
        model=DEFAULT_MODEL,
        prompt_version=PROMPT_VERSION,
    )


def _build_clinician_note(payload: PDFPayload) -> str:
    try:
        convo = payload.conversation or []
        convo_text = []
        for turn in convo[:30]:
            if not isinstance(turn, dict):
                continue
            role = str(turn.get("role", "")).strip()
            msg = str(turn.get("content", turn.get("message", ""))).strip()
            if msg:
                convo_text.append(f"{role}: {msg}")
        convo_blob = "\n".join(convo_text) if convo_text else "(no follow-up conversation)"

        system = (
            "You are writing a SHORT clinic-facing note for a physician or clinical staff member.\n"
            "This is based on a NON-diagnostic psychological screening workflow.\n"
            "Write in a concise, professional, medically oriented style.\n"
            "Do NOT diagnose. Do NOT prescribe treatment. Do NOT mention medication.\n"
            "Integrate:\n"
            "1. the original screening findings,\n"
            "2. the overall domain/risk pattern,\n"
            "3. the clarifications from the follow-up conversation.\n"
            "Do not over-focus on only the last conversation turns.\n"
            "Return plain text only, 5-8 sentences maximum.\n"
            "This note is for clinic/doctor documentation, so it should read like a brief professional summary.\n"
        )

        user = (
            f"Staff ID: {payload.mrn}\n"
            f"Organization: {payload.organization or 'not specified'}\n"
            f"Role: {payload.role or 'not specified'}\n"
            f"Unit/Department: {payload.unit or 'not specified'}\n"
            f"Shift: {payload.shift or 'not specified'}\n"
            f"Risk: {payload.ai_risk_color} ({payload.ai_risk_percent:.1f}%)\n"
            f"AI Scores: {json.dumps(payload.ai_scores, ensure_ascii=False)}\n"
            f"Initial explanation: {payload.ai_explanation}\n"
            f"Key signals: {json.dumps(payload.ai_key_signals, ensure_ascii=False)}\n"
            f"Follow-up conversation:\n{convo_blob}\n"
        )

        note = _call_openai([
            {"role": "system", "content": system},
            {"role": "user", "content": user},
        ]).strip()

        return note or "Clinic-facing summary could not be generated."
    except Exception:
        return "Clinic-facing summary could not be generated."


@router.post("/ai/report/pdf")
def report_pdf(payload: PDFPayload):
    buf = io.BytesIO()
    c = canvas.Canvas(buf, pagesize=letter)
    width, height = letter

    clinician_note = _build_clinician_note(payload)

    y = height - 50
    c.setFont("Helvetica-Bold", 14)
    c.drawString(50, y, "AI Staff Psychological Screening Report (Non-Diagnostic)")
    y -= 24

    c.setFont("Helvetica", 10)
    c.drawString(50, y, f"Staff ID: {payload.mrn}")
    y -= 14
    if payload.organization:
        c.drawString(50, y, f"Organization: {payload.organization}")
        y -= 14
    if payload.role:
        c.drawString(50, y, f"Role: {payload.role}")
        y -= 14
    if payload.unit:
        c.drawString(50, y, f"Unit/Department: {payload.unit}")
        y -= 14
    if payload.shift:
        c.drawString(50, y, f"Shift: {payload.shift}")
        y -= 14

    c.drawString(50, y, f"Risk: {str(payload.ai_risk_color).upper()} ({float(payload.ai_risk_percent):.1f}%)")
    y -= 18

    if payload.used_theories:
        c.setFont("Helvetica-Bold", 11)
        c.drawString(50, y, "Theories Used (AI-selected)")
        y -= 14
        c.setFont("Helvetica", 10)
        for t in payload.used_theories[:14]:
            c.drawString(60, y, f"- {t}")
            y -= 12
            if y < 80:
                c.showPage()
                y = height - 50
                c.setFont("Helvetica", 10)
        y -= 6

    def _wrap_lines(txt: str, width_: int = 95):
        return [t.strip() for t in re.findall(rf".{{1,{width_}}}(?:\s+|$)", txt) if t.strip()]

    def _domain_counts(qs):
        counts_ = {k: 0 for k in DOMAIN_KEYS}
        for q in qs:
            d = str(q.get("domain", "")).strip()
            if d in counts_:
                counts_[d] += 1
        return counts_

    def _domain_theories(qs):
        out_ = {k: set() for k in DOMAIN_KEYS}
        for q in qs:
            d = str(q.get("domain", "")).strip()
            th = str(q.get("theory", "")).strip()
            if d in out_ and th:
                out_[d].add(th)
        return {k: sorted(list(v)) for k, v in out_.items()}

    def _signal_label(score, max_score):
        if max_score <= 0:
            return "Not assessed (no items generated for this domain)."
        ratio = float(score) / float(max_score) if max_score else 0.0
        if ratio < 0.25:
            return "Low signal in this domain."
        if ratio < 0.50:
            return "Mild signal in this domain."
        if ratio < 0.75:
            return "Moderate signal in this domain."
        return "High signal in this domain."

    DOMAIN_TITLES = {
        "anxiety": "Anxiety",
        "mood": "Mood",
        "info": "Information / Clarity",
        "coping": "Coping / Resources",
        "safety": "Psychological Safety",
    }

    DOMAIN_MEANINGS = {
        "anxiety": "Mental pressure and worry signals (e.g., tension, racing thoughts, feeling on-edge) that can affect focus and performance at work.",
        "mood": "Emotional balance and energy (e.g., irritability, low motivation, emotional exhaustion) that can influence engagement and resilience at work.",
        "info": "Clarity and predictability (e.g., uncertainty, unclear expectations, missing information) that can increase stress and reduce confidence in tasks.",
        "coping": "Coping capacity and resources (e.g., sense of control, recovery, support-seeking, workload management) used to handle job demands.",
        "safety": "Sense of trust and safety to speak up (e.g., feeling supported, comfortable asking questions, reporting issues) that impacts teamwork and risk management.",
    }

    counts = _domain_counts(payload.questions or [])
    theories_by_domain = _domain_theories(payload.questions or [])

    c.setFont("Helvetica-Bold", 12)
    c.drawString(50, y, "How to read the domain scores")
    y -= 18
    c.setFont("Helvetica", 10)

    intro = (
        "OpenAI uses multiple psychological theories to design your questions. "
        "For clarity, the results are grouped into five stable domains. "
        "The max score is dynamic because it depends on how many questions were generated in each domain "
        "for your role/organization."
    )
    for line in _wrap_lines(intro, 100):
        c.drawString(50, y, line)
        y -= 12
        if y < 80:
            c.showPage()
            y = height - 50
            c.setFont("Helvetica", 10)
    y -= 6

    for k in DOMAIN_KEYS:
        score = int(payload.ai_scores.get(k, 0) or 0)
        max_score = 4 * int(counts.get(k, 0))
        title = DOMAIN_TITLES.get(k, k)
        sig = _signal_label(score, max_score)
        theories = theories_by_domain.get(k, []) or []
        theories_txt = " • ".join(theories) if theories else "Not specified for this domain."

        c.setFont("Helvetica-Bold", 11)
        c.drawString(50, y, f"{title}: {score}/{max_score} — {sig}")
        y -= 14
        if y < 80:
            c.showPage()
            y = height - 50
            c.setFont("Helvetica", 10)

        c.setFont("Helvetica-Bold", 10)
        c.drawString(50, y, "Domain meaning:")
        y -= 12
        c.setFont("Helvetica", 10)
        for line in _wrap_lines(DOMAIN_MEANINGS.get(k, ""), 105):
            c.drawString(60, y, line)
            y -= 12
            if y < 80:
                c.showPage()
                y = height - 50
                c.setFont("Helvetica", 10)

        c.setFont("Helvetica-Bold", 10)
        c.drawString(50, y, "Theories feeding this domain (from your generated questions):")
        y -= 12
        c.setFont("Helvetica", 10)
        for line in _wrap_lines(theories_txt, 105):
            c.drawString(60, y, line)
            y -= 12
            if y < 80:
                c.showPage()
                y = height - 50
                c.setFont("Helvetica", 10)

        y -= 10
        if y < 80:
            c.showPage()
            y = height - 50
            c.setFont("Helvetica", 10)

    why = (
        "They act as a stable summary layer so the report stays interpretable and comparable across roles "
        "and organizations, while OpenAI remains free to choose and weight many different theories at the question level."
    )
    c.setFont("Helvetica-Bold", 10)
    c.drawString(50, y, "Why only these domains:")
    y -= 12
    c.setFont("Helvetica", 10)
    for line in _wrap_lines(why, 105):
        c.drawString(60, y, line)
        y -= 12
        if y < 80:
            c.showPage()
            y = height - 50
            c.setFont("Helvetica", 10)
    y -= 8

    c.setFont("Helvetica-Bold", 11)
    c.drawString(50, y, "Key Signals")
    y -= 14
    c.setFont("Helvetica", 10)
    for s in (payload.ai_key_signals or [])[:10]:
        c.drawString(60, y, f"- {s}")
        y -= 12
        if y < 80:
            c.showPage()
            y = height - 50
            c.setFont("Helvetica", 10)

    y -= 18
    c.setFont("Helvetica-Bold", 11)
    c.drawString(50, y, "Explanation")
    y -= 14
    c.setFont("Helvetica", 10)

    explanation = (payload.ai_explanation or "").strip()
    for line in re.findall(r".{1,95}(?:\s+|$)", explanation):
        c.drawString(60, y, line.strip())
        y -= 12
        if y < 80:
            c.showPage()
            y = height - 50
            c.setFont("Helvetica", 10)

    y -= 20
    qs = payload.questions or []
    resp_map = payload.responses or {}

    if isinstance(qs, list) and len(qs) > 0:
        c.showPage()
        y = height - 50
        c.setFont("Helvetica-Bold", 12)
        c.drawString(50, y, "Questionnaire (Q/A)")
        y -= 18
        c.setFont("Helvetica", 9)

        labels = ["Not at all", "A little", "Moderately", "Quite a bit", "Extremely"]

        for q in qs[:80]:
            if not isinstance(q, dict):
                continue
            qid = q.get("id")
            qtext = str(q.get("text", "")).strip()
            theory = str(q.get("theory", "")).strip()

            ans = None
            if qid is not None:
                ans = resp_map.get(qid, resp_map.get(str(qid), None))

            ans_label = ""
            if ans is not None:
                try:
                    aint = int(ans)
                    if 0 <= aint <= 4:
                        ans_label = f"{aint} ({labels[aint]})"
                    else:
                        ans_label = str(ans)
                except Exception:
                    ans_label = str(ans)

            line = f"[{theory}] Q{qid}: {qtext}  |  A: {ans_label}"
            for part in re.findall(r".{1,110}(?:\s+|$)", line):
                c.drawString(55, y, part.strip())
                y -= 11
                if y < 60:
                    c.showPage()
                    y = height - 50
                    c.setFont("Helvetica", 9)

    y -= 20
    convo = payload.conversation or []
    if isinstance(convo, list) and len(convo) > 0:
        c.showPage()
        y = height - 50
        c.setFont("Helvetica-Bold", 12)
        c.drawString(50, y, "Conversation Transcript")
        y -= 18
        c.setFont("Helvetica", 9)

        for turn in convo[:80]:
            if not isinstance(turn, dict):
                continue
            role = str(turn.get("role", "")).strip()
            msg = str(turn.get("content", turn.get("message", ""))).strip()
            line = f"{role}: {msg}"

            for part in re.findall(r".{1,110}(?:\s+|$)", line):
                c.drawString(55, y, part.strip())
                y -= 11
                if y < 60:
                    c.showPage()
                    y = height - 50
                    c.setFont("Helvetica", 9)

    if clinician_note.strip():
        c.showPage()
        y = height - 50
        c.setFont("Helvetica-Bold", 12)
        c.drawString(50, y, "Clinic / Doctor Note")
        y -= 18

        c.setFont("Helvetica", 10)
        for line in re.findall(r".{1,100}(?:\s+|$)", clinician_note):
            c.drawString(55, y, line.strip())
            y -= 12
            if y < 60:
                c.showPage()
                y = height - 50
                c.setFont("Helvetica", 10)

    c.save()
    buf.seek(0)

    filename = f"staff_report_{payload.mrn or 'staff'}.pdf"
    headers = {"Content-Disposition": f'attachment; filename="{filename}"'}
    return StreamingResponse(buf, media_type="application/pdf", headers=headers)