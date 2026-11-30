BEGIN;

-- Crea la versión nueva solo si sigue activa la regla inicial original.
-- Conserva la versión anterior para que las estimaciones históricas sigan auditables.
DO $$
DECLARE
  regla_anterior tarifa.regla_tarifa%ROWTYPE;
BEGIN
  SELECT *
  INTO regla_anterior
  FROM tarifa.regla_tarifa
  WHERE activa = TRUE
  FOR UPDATE;

  IF FOUND
    AND regla_anterior.version = 1
    AND regla_anterior.autor_id = 'sistema'
    AND regla_anterior.multiplicador_maximo_escalado = 20000
    AND regla_anterior.factores->>'lluvia_con_precipitacion_escalado' = '11000'
    AND regla_anterior.factores#>>'{horario,MADRUGADA}' = '10000'
    AND NOT EXISTS (SELECT 1 FROM tarifa.regla_tarifa WHERE version > 1)
  THEN
    UPDATE tarifa.regla_tarifa
    SET activa = FALSE
    WHERE version = regla_anterior.version;

    INSERT INTO tarifa.regla_tarifa (
      version,
      tarifa_base_pesos,
      precio_por_kilometro_pesos,
      precio_por_minuto_pesos,
      multiplicador_minimo_escalado,
      multiplicador_maximo_escalado,
      factores,
      autor_id,
      activa
    )
    VALUES (
      regla_anterior.version + 1,
      regla_anterior.tarifa_base_pesos,
      regla_anterior.precio_por_kilometro_pesos,
      regla_anterior.precio_por_minuto_pesos,
      regla_anterior.multiplicador_minimo_escalado,
      50000,
      jsonb_set(
        jsonb_set(regla_anterior.factores, '{lluvia_con_precipitacion_escalado}', '20000'::jsonb, TRUE),
        '{horario,MADRUGADA}',
        '13000'::jsonb,
        TRUE
      ),
      'sistema',
      TRUE
    );
  END IF;
END
$$;

COMMIT;