-- =========================================================
-- Semana 4 - Evaluación Formativa
-- "Usando cursores explícitos complejos para procesar información masiva"
-- Integrantes: Andrea Rosero, Javiera Mulchi
-- Docente: Lourdes Townsend
-- =========================================================

SET SERVEROUTPUT ON
SET VERIFY OFF
SET FEEDBACK ON
SET LINESIZE 220
SET PAGESIZE 200

-- =========================================================
-- VARIABLES BIND (paramétricas)
-- =========================================================
-- Tramos de monto anual 
VAR b_tramo1_inf NUMBER
VAR b_tramo1_sup NUMBER
VAR b_tramo2_inf NUMBER
VAR b_tramo2_sup NUMBER
VAR b_tramo3_inf NUMBER

-- Año objetivo  
VAR b_anno_informe NUMBER

BEGIN
  :b_tramo1_inf := 500000;
  :b_tramo1_sup := 700000;

  :b_tramo2_inf := 700001;
  :b_tramo2_sup := 900000;

  :b_tramo3_inf := 900001;

  :b_anno_informe := EXTRACT(YEAR FROM SYSDATE) - 1;
END;
/

-- =========================================================
--  CASO 1  
-- =========================================================
DECLARE
-- 1.1 VARRAY: puntos base y extras
  TYPE t_puntos_varray IS VARRAY(4) OF PLS_INTEGER;
-- (1)=base 250, (2)=extra 300, (3)=extra 550, (4)=extra 700
  v_puntos t_puntos_varray := t_puntos_varray(250, 300, 550, 700);

 -- 1.2 Registro PL/SQL 
  TYPE r_det IS RECORD (
    numrun          NUMBER,
    dvrun           VARCHAR2(1),
    nro_tarjeta     NUMBER,
    nro_transaccion NUMBER,
    fecha_trans     DATE,
    monto_trans     NUMBER,          -- SIN interés
    tipo_trans      VARCHAR2(100),
    tipo_cliente    VARCHAR2(100)
  );
  v_det r_det;

-- 1.3 Variable de cursor (
  TYPE t_refcur IS REF CURSOR;
  c_detalle t_refcur;

-- 1.4 Cursor explícito con parámetro  
  CURSOR c_resumen (p_mes_anno VARCHAR2) IS
    SELECT
      p_mes_anno AS mes_anno,
      SUM(CASE WHEN UPPER(tipo_transaccion) LIKE 'COMPRA%' THEN monto_transaccion ELSE 0 END) AS monto_total_compras,
      SUM(CASE WHEN UPPER(tipo_transaccion) LIKE 'COMPRA%' THEN puntos_allthebest ELSE 0 END) AS total_puntos_compras,
      SUM(CASE WHEN UPPER(tipo_transaccion) LIKE 'AVANCE%' AND UPPER(tipo_transaccion) NOT LIKE 'S%AVANCE%' THEN monto_transaccion ELSE 0 END) AS monto_total_avances,
      SUM(CASE WHEN UPPER(tipo_transaccion) LIKE 'AVANCE%' AND UPPER(tipo_transaccion) NOT LIKE 'S%AVANCE%' THEN puntos_allthebest ELSE 0 END) AS total_puntos_avances,
      SUM(CASE WHEN UPPER(tipo_transaccion) LIKE 'S%AVANCE%' OR UPPER(tipo_transaccion) LIKE '%SPER AVANCE%' THEN monto_transaccion ELSE 0 END) AS monto_total_savances,
      SUM(CASE WHEN UPPER(tipo_transaccion) LIKE 'S%AVANCE%' OR UPPER(tipo_transaccion) LIKE '%SPER AVANCE%' THEN puntos_allthebest ELSE 0 END) AS total_puntos_savances
    FROM DETALLE_PUNTOS_TARJETA_CATB
    WHERE TO_CHAR(fecha_transaccion,'MMYYYY') = p_mes_anno;

-- 1.5 Colección de meses  
  TYPE t_mes_tab IS TABLE OF VARCHAR2(6);
  v_meses t_mes_tab := t_mes_tab();

-- 1.6 Variables de negocio / cálculo
  v_anno_objetivo NUMBER := :b_anno_informe;
  v_mes_anno VARCHAR2(6);

  v_total_anual_cliente NUMBER := 0;
  v_puntos_total PLS_INTEGER := 0;
  v_puntos_extra_por_100k PLS_INTEGER := 0;
  v_cant_100k PLS_INTEGER := 0;

  v_last_numrun NUMBER := NULL;

-- 1.7 Procedimiento 
  PROCEDURE add_mes(p_mes VARCHAR2) IS
    v_exists BOOLEAN := FALSE;
  BEGIN
    FOR i IN 1 .. v_meses.COUNT LOOP
      IF v_meses(i) = p_mes THEN
        v_exists := TRUE;
        EXIT;
      END IF;
    END LOOP;

    IF NOT v_exists THEN
      v_meses.EXTEND;
      v_meses(v_meses.COUNT) := p_mes;
    END IF;
  END;

BEGIN
  DBMS_OUTPUT.PUT_LINE('CASO 1 - Año objetivo (año anterior): ' || v_anno_objetivo);

-- 1.8 TRUNCATE  
  EXECUTE IMMEDIATE 'TRUNCATE TABLE DETALLE_PUNTOS_TARJETA_CATB';
  EXECUTE IMMEDIATE 'TRUNCATE TABLE RESUMEN_PUNTOS_TARJETA_CATB';

-- 1.9 Cursor variable 
  OPEN c_detalle FOR
    SELECT
      cl.numrun,
      cl.dvrun,
      tc.nro_tarjeta,
      tr.nro_transaccion,
      tr.fecha_transaccion,
      tr.monto_transaccion,
      tt.nombre_tptran_tarjeta AS tipo_transaccion,
      tcl.nombre_tipo_cliente  AS tipo_cliente
    FROM TRANSACCION_TARJETA_CLIENTE tr
    JOIN TARJETA_CLIENTE tc
      ON tc.nro_tarjeta = tr.nro_tarjeta
    JOIN CLIENTE cl
      ON cl.numrun = tc.numrun
    JOIN TIPO_CLIENTE tcl
      ON tcl.cod_tipo_cliente = cl.cod_tipo_cliente
    JOIN TIPO_TRANSACCION_TARJETA tt
      ON tt.cod_tptran_tarjeta = tr.cod_tptran_tarjeta
    WHERE EXTRACT(YEAR FROM tr.fecha_transaccion) = v_anno_objetivo
    ORDER BY tr.fecha_transaccion ASC, cl.numrun ASC, tr.nro_transaccion ASC;

-- 1.10 Loop de procesamiento masivo  
  LOOP
    FETCH c_detalle INTO v_det;
    EXIT WHEN c_detalle%NOTFOUND;

    -- Mes/año MMYYYY
    v_mes_anno := TO_CHAR(v_det.fecha_trans, 'MMYYYY');
    add_mes(v_mes_anno);

    -- Total anual del cliente  
    IF v_last_numrun IS NULL OR v_last_numrun <> v_det.numrun THEN
      SELECT NVL(SUM(tr2.monto_transaccion), 0)
        INTO v_total_anual_cliente
        FROM TRANSACCION_TARJETA_CLIENTE tr2
        JOIN TARJETA_CLIENTE tc2
          ON tc2.nro_tarjeta = tr2.nro_tarjeta
       WHERE tc2.numrun = v_det.numrun
         AND EXTRACT(YEAR FROM tr2.fecha_transaccion) = v_anno_objetivo;

      v_last_numrun := v_det.numrun;
    END IF;

    -- Bloques de 100.000
    v_cant_100k := TRUNC(v_det.monto_trans / 100000);

    -- 250 por bloque
    v_puntos_total := v_cant_100k * v_puntos(1);

    -- Solo Dueña/o de casa o Pensionados y 3ra edad
    v_puntos_extra_por_100k := 0;

    IF UPPER(v_det.tipo_cliente) LIKE 'DUE%' OR UPPER(v_det.tipo_cliente) LIKE 'PENS%' THEN
      IF v_total_anual_cliente BETWEEN :b_tramo1_inf AND :b_tramo1_sup THEN
        v_puntos_extra_por_100k := v_puntos(2);
      ELSIF v_total_anual_cliente BETWEEN :b_tramo2_inf AND :b_tramo2_sup THEN
        v_puntos_extra_por_100k := v_puntos(3);
      ELSIF v_total_anual_cliente >= :b_tramo3_inf THEN
        v_puntos_extra_por_100k := v_puntos(4);
      ELSE
        v_puntos_extra_por_100k := 0;
      END IF;

      v_puntos_total := v_puntos_total + (v_cant_100k * v_puntos_extra_por_100k);
    END IF;

    -- Insert DETALLE
    INSERT INTO DETALLE_PUNTOS_TARJETA_CATB
      (numrun, dvrun, nro_tarjeta, nro_transaccion, fecha_transaccion,
       tipo_transaccion, monto_transaccion, puntos_allthebest)
    VALUES
      (v_det.numrun, v_det.dvrun, v_det.nro_tarjeta, v_det.nro_transaccion, v_det.fecha_trans,
       SUBSTR(v_det.tipo_trans, 1, 40), v_det.monto_trans, v_puntos_total);
  END LOOP;

  CLOSE c_detalle;

-- 1.11 Insertar RESUMEN usando cursor explícito con parámetro (orden ascendente)
  v_meses.DELETE;
  FOR m IN (
    SELECT DISTINCT TO_CHAR(fecha_transaccion,'MMYYYY') AS mes_anno
      FROM DETALLE_PUNTOS_TARJETA_CATB
     ORDER BY TO_CHAR(fecha_transaccion,'MMYYYY')
  ) LOOP
    v_meses.EXTEND;
    v_meses(v_meses.COUNT) := m.mes_anno;
  END LOOP;

  FOR i IN 1 .. v_meses.COUNT LOOP
    FOR r IN c_resumen(v_meses(i)) LOOP
      INSERT INTO RESUMEN_PUNTOS_TARJETA_CATB
        (mes_anno,
         monto_total_compras, total_puntos_compras,
         monto_total_avances, total_puntos_avances,
         monto_total_savances, total_puntos_savances)
      VALUES
        (r.mes_anno,
         r.monto_total_compras, r.total_puntos_compras,
         r.monto_total_avances, r.total_puntos_avances,
         r.monto_total_savances, r.total_puntos_savances);
    END LOOP;
  END LOOP;

  COMMIT;
  DBMS_OUTPUT.PUT_LINE('CASO 1 OK - Tablas DETALLE/RESUMEN cargadas.');

EXCEPTION
  WHEN OTHERS THEN
    ROLLBACK;
    DBMS_OUTPUT.PUT_LINE('CASO 1 ERROR: ' || SQLERRM);
    RAISE;
END;
/
-- FIN CASO 1


-- =========================================================
-- 2) CASO 2 - APORTE SBIF
-- =========================================================
DECLARE
  v_anno_ejecucion NUMBER := EXTRACT(YEAR FROM SYSDATE);

  -- Cursor explícito DETALLE
  CURSOR c_detalle IS
    SELECT
      cl.numrun,
      cl.dvrun,
      tc.nro_tarjeta,
      tr.nro_transaccion,
      tr.fecha_transaccion,
      tt.nombre_tptran_tarjeta AS tipo_transaccion,
      tr.monto_total_transaccion AS monto_total
    FROM TRANSACCION_TARJETA_CLIENTE tr
    JOIN TARJETA_CLIENTE tc
      ON tc.nro_tarjeta = tr.nro_tarjeta
    JOIN CLIENTE cl
      ON cl.numrun = tc.numrun
    JOIN TIPO_TRANSACCION_TARJETA tt
      ON tt.cod_tptran_tarjeta = tr.cod_tptran_tarjeta
    WHERE EXTRACT(YEAR FROM tr.fecha_transaccion) = v_anno_ejecucion
      AND UPPER(tt.nombre_tptran_tarjeta) LIKE '%AVANCE%'
    ORDER BY tr.fecha_transaccion ASC, cl.numrun ASC;

  -- Cursor explícito RESUMEN con parámetro
  CURSOR c_resumen(p_mes_anno VARCHAR2, p_tipo VARCHAR2) IS
    SELECT
      p_mes_anno AS mes_anno,
      p_tipo     AS tipo_transaccion,
      NVL(SUM(monto_transaccion), 0) AS monto_total_transacciones,
      NVL(SUM(aporte_sbif), 0)       AS aporte_total_abif
    FROM DETALLE_APORTE_SBIF
    WHERE TO_CHAR(fecha_transaccion,'MMYYYY') = p_mes_anno
      AND tipo_transaccion = p_tipo;

  TYPE t_list IS TABLE OF VARCHAR2(40);
  v_meses t_list := t_list();
  v_tipos t_list := t_list();

  v_mes_anno VARCHAR2(6);
  v_pct NUMBER;
  v_aporte NUMBER;

  PROCEDURE add_item(p_list IN OUT t_list, p_value VARCHAR2) IS
    v_exists BOOLEAN := FALSE;
  BEGIN
    FOR i IN 1 .. p_list.COUNT LOOP
      IF p_list(i) = p_value THEN
        v_exists := TRUE;
        EXIT;
      END IF;
    END LOOP;

    IF NOT v_exists THEN
      p_list.EXTEND;
      p_list(p_list.COUNT) := p_value;
    END IF;
  END;

BEGIN
  DBMS_OUTPUT.PUT_LINE('CASO 2 - Año ejecución: ' || v_anno_ejecucion);

  EXECUTE IMMEDIATE 'TRUNCATE TABLE DETALLE_APORTE_SBIF';
  EXECUTE IMMEDIATE 'TRUNCATE TABLE RESUMEN_APORTE_SBIF';

  -- Procesar cada avance/súper avance
  FOR r IN c_detalle LOOP
    v_mes_anno := TO_CHAR(r.fecha_transaccion, 'MMYYYY');
    add_item(v_meses, v_mes_anno);
    add_item(v_tipos, SUBSTR(r.tipo_transaccion, 1, 40));

    -- Obtener porcentaje desde TRAMO_APORTE_SBIF (tramo cerrado)
    SELECT t.porc_aporte_sbif
      INTO v_pct
      FROM TRAMO_APORTE_SBIF t
     WHERE r.monto_total BETWEEN t.tramo_inf_av_sav AND t.tramo_sup_av_sav;

    -- Cálculo del aporte en PL/SQL (no en SELECT)
    v_aporte := ROUND(r.monto_total * (v_pct / 100));

    INSERT INTO DETALLE_APORTE_SBIF
      (numrun, dvrun, nro_tarjeta, nro_transaccion, fecha_transaccion,
       tipo_transaccion, monto_transaccion, aporte_sbif)
    VALUES
      (r.numrun, r.dvrun, r.nro_tarjeta, r.nro_transaccion, r.fecha_transaccion,
       SUBSTR(r.tipo_transaccion, 1, 40), r.monto_total, v_aporte);
  END LOOP;

  -- Armar meses y tipos desde la tabla DETALLE (orden ascendente)
  v_meses.DELETE;
  FOR m IN (
    SELECT DISTINCT TO_CHAR(fecha_transaccion,'MMYYYY') AS mes_anno
      FROM DETALLE_APORTE_SBIF
     ORDER BY TO_CHAR(fecha_transaccion,'MMYYYY')
  ) LOOP
    v_meses.EXTEND;
    v_meses(v_meses.COUNT) := m.mes_anno;
  END LOOP;

  v_tipos.DELETE;
  FOR t IN (
    SELECT DISTINCT tipo_transaccion
      FROM DETALLE_APORTE_SBIF
     ORDER BY tipo_transaccion
  ) LOOP
    v_tipos.EXTEND;
    v_tipos(v_tipos.COUNT) := t.tipo_transaccion;
  END LOOP;

  -- Insertar RESUMEN (orden por mes/año y tipo)
  FOR i IN 1 .. v_meses.COUNT LOOP
    FOR j IN 1 .. v_tipos.COUNT LOOP
      FOR s IN c_resumen(v_meses(i), v_tipos(j)) LOOP
        IF s.monto_total_transacciones > 0 THEN
          INSERT INTO RESUMEN_APORTE_SBIF
            (mes_anno, tipo_transaccion, monto_total_transacciones, aporte_total_abif)
          VALUES
            (s.mes_anno, s.tipo_transaccion, s.monto_total_transacciones, s.aporte_total_abif);
        END IF;
      END LOOP;
    END LOOP;
  END LOOP;

  COMMIT;
  DBMS_OUTPUT.PUT_LINE('CASO 2 OK - Tablas DETALLE/RESUMEN cargadas.');

EXCEPTION
  WHEN OTHERS THEN
    ROLLBACK;
    DBMS_OUTPUT.PUT_LINE('CASO 2 ERROR: ' || SQLERRM);
    RAISE;
END;
/
-- FIN CASO 2
