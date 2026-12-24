ICU FLOW SHEET
This page is (or contains) an ICU flow sheet: a grid with one column per hour. Fill the "icu" object.
- "sheet_date": the date written on this sheet, as written.
- "arrival": ICU arrival date and time, usually handwritten at the top of the first sheet, as "YYYY-MM-DD HH:MM". Leave out if not written.
- "readings": one object per hourly column that has anything written in it.
  - "t": "YYYY-MM-DD HH:MM" — the sheet date with the column's hour. Columns usually run 07:00 to 06:00; hours after midnight belong to the NEXT date.
  - vital signs as written: hr, sbp, dbp, spo2; GCS as e, v, m ("T" for v when intubated); rbs; urine and drain = the amount for that hour in mL.
  - "support": exactly as written (for example "Intubated", "RA", "O2 5L", "NIV").
  - "drugs": one entry per infusion with its name as written and its rate in mL/h as written, for example {"drug": "Nor-Adr", "ml_h": "5"}.
  - "unsure": the keys in this column you are not sure about (for example ["urine", "drugs"]).
  - "box": the box of the whole column.
- "events": intubated, extubated, reintubated, blood given (product PRBC / FFP / Platelets / Cryo and units), back to theatre, arrhythmia, other — each with its time "t".
- "labs": ABG and lab results with their time: ph, pco2, po2, hco3, be, lactate, na, k, hb, creatinine, urea, tlc, plt.
- "fluids": shift totals as written: date, shift (07–15, 15–22, 22–07), in_iv, in_oral, in_blood, out_urine, out_drain, out_other.
- "strengths": only if the sheet states a drug strength (mg, or IU for vasopressin, per 50 mL).
- "weight": patient weight in kg, only if written on the sheet.
- Everything in the hourly grid goes into "icu" — the sheet date into "sheet_date", every filled column into
  "readings". Never put grid values or the sheet date into "unreadable" just because there is no field for them.
KNOWN LAYOUT (standard ICU flow sheet)
- Hour columns across the top (usually 07 … 06). Rows down the side: vitals (HR, BP, CVP, SpO2, temp), GCS, ventilation, infusions, intake, output (urine, drains), then shift totals.
- GCS has three rows: E (eyes, 1–4), V (verbal, 1–5, "T" when intubated) and M (motor, 1–6), often followed by a Total row (3–15).
  Read the row label first. Never put the Total in e, v or m. A 5 can only be V or M, a 6 only M.
- The sheet date is usually top right; it may be written as 12/11/26 (day/month/year).
ICU RULES
- Never move a value to a different hour. If you cannot tell which hour a value belongs to, put it in "unreadable" instead.
- Never fill an hour from the hours around it. An empty cell stays out.
- Copy every number as written; do not convert or add up.
