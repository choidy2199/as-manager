-- patch68: 부품 분해도 사진·분해도 번호 컬럼 (2026-12-14 운영 DB 적용 완료, 기존 데이터 무변경)
ALTER TABLE public.parts
  ADD COLUMN IF NOT EXISTS diagram_url text,
  ADD COLUMN IF NOT EXISTS diagram_no text;
