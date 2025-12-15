-- =====================================================
-- PRY2205 EXP3 SEMANA 8
-- Compatible con Oracle Cloud
-- =====================================================
/* ===============================================================
   BLOQUE 1 – CASO 1: SEGURIDAD (RE-EJECUTABLE)
   CONECTADO COMO SYS / SYSTEM
   =============================================================== */

BEGIN
  EXECUTE IMMEDIATE 'CREATE ROLE PRY2205_ROL_D';
EXCEPTION
  WHEN OTHERS THEN
    IF SQLCODE != -1921 THEN RAISE; END IF;
END;
/

BEGIN
  EXECUTE IMMEDIATE 'CREATE ROLE PRY2205_ROL_P';
EXCEPTION
  WHEN OTHERS THEN
    IF SQLCODE != -1921 THEN RAISE; END IF;
END;
/

BEGIN
  EXECUTE IMMEDIATE '
    CREATE USER PRY2205_USER1 IDENTIFIED BY User1_2024$OK
    DEFAULT TABLESPACE DATA
    QUOTA UNLIMITED ON DATA';
EXCEPTION
  WHEN OTHERS THEN
    IF SQLCODE != -1920 THEN RAISE; END IF;
END;
/

BEGIN
  EXECUTE IMMEDIATE '
    CREATE USER PRY2205_USER2 IDENTIFIED BY User2_2024$OK
    DEFAULT TABLESPACE DATA
    QUOTA 50M ON DATA';
EXCEPTION
  WHEN OTHERS THEN
    IF SQLCODE != -1920 THEN RAISE; END IF;
END;
/

GRANT CREATE SESSION, CREATE TABLE, CREATE VIEW TO PRY2205_USER1;
GRANT CREATE SESSION, CREATE TABLE TO PRY2205_USER2;

GRANT PRY2205_ROL_D TO PRY2205_USER1;
GRANT PRY2205_ROL_P TO PRY2205_USER2;

-- Validaciones 

SELECT role
FROM dba_roles
WHERE role IN ('PRY2205_ROL_D', 'PRY2205_ROL_P');

SELECT username, default_tablespace
FROM dba_users
WHERE username IN ('PRY2205_USER1', 'PRY2205_USER2');

SELECT grantee, granted_role
FROM dba_role_privs
WHERE grantee IN ('PRY2205_USER1', 'PRY2205_USER2');


-- =====================================================
-- CASO 2: MODELO DE DATOS, POBLADO Y VALIDACIONES
-- =====================================================

-- CONECTADO COMO: PRY2205_USER1
-- Cargar SQL poblamiento 

-- -----------------------------------------------------
-- 2.1 Validación de estructura del modelo
-- -----------------------------------------------------

SELECT table_name
FROM user_tables
ORDER BY table_name;

SELECT table_name, constraint_name
FROM user_constraints
WHERE constraint_type = 'P'
ORDER BY table_name;

SELECT table_name, constraint_name
FROM user_constraints
WHERE constraint_type = 'R'
ORDER BY table_name;

SELECT table_name, column_name
FROM user_tab_columns
WHERE nullable = 'N'
ORDER BY table_name, column_name;


-- -----------------------------------------------------
-- 2.2 Validación de poblado de datos
-- -----------------------------------------------------

SELECT 'ALUMNO' tabla, COUNT(*) registros FROM alumno
UNION ALL
SELECT 'CARRERA', COUNT(*) FROM carrera
UNION ALL
SELECT 'LIBRO', COUNT(*) FROM libro
UNION ALL
SELECT 'EJEMPLAR', COUNT(*) FROM ejemplar
UNION ALL
SELECT 'PRESTAMO', COUNT(*) FROM prestamo;


-- -----------------------------------------------------
-- 2.3 Validación de reglas de negocio
-- -----------------------------------------------------

-- No deben existir préstamos con fecha inválida
SELECT COUNT(*) prestamos_invalidos
FROM prestamo
WHERE fecha_entrega < fecha_termino;

-- No deben existir alumnos sin carrera asociada
SELECT COUNT(*) alumnos_sin_carrera
FROM alumno a
LEFT JOIN carrera c ON a.carreraid = c.carreraid
WHERE c.carreraid IS NULL;



-- =====================================================
-- 2.4.1 Informe CONTROL_STOCK_LIBROS
-- CONECTADO COMO: PRY2205_USER1
-- HABILITAR CONSULTA DE DATOS PARA CONTROL DE STOCK
-- (Privilegios DIRECTOS, no por rol)
-- =====================================================

GRANT SELECT ON libro     TO PRY2205_USER2;
GRANT SELECT ON ejemplar  TO PRY2205_USER2;
GRANT SELECT ON prestamo  TO PRY2205_USER2;

-- -----------------------------------------------------
-- 2.4.2 Informe CONTROL_STOCK_LIBROS
-- CONECTADO COMO: PRY2205_USER2
-- -----------------------------------------------------

BEGIN
  EXECUTE IMMEDIATE 'DROP TABLE CONTROL_STOCK_LIBROS PURGE';
EXCEPTION
  WHEN OTHERS THEN
    NULL;
END;
/

CREATE TABLE CONTROL_STOCK_LIBROS AS
SELECT
    ROW_NUMBER() OVER (ORDER BY l.libroid) AS id_control,
    l.libroid,
    l.nombre_libro,
    COUNT(e.ejemplarid) AS total_ejemplares,
    COUNT(p.prestamoid) AS en_prestamo,
    COUNT(e.ejemplarid) - COUNT(p.prestamoid) AS disponibles,
    ROUND((COUNT(p.prestamoid) / COUNT(e.ejemplarid)) * 100, 2) AS porcentaje_prestamo,
    CASE
        WHEN (COUNT(e.ejemplarid) - COUNT(p.prestamoid)) > 2 THEN 'S'
        ELSE 'N'
    END AS stock_critico
FROM PRY2205_USER1.libro l
JOIN PRY2205_USER1.ejemplar e
     ON l.libroid = e.libroid
LEFT JOIN PRY2205_USER1.prestamo p
       ON e.ejemplarid = p.ejemplarid
      AND p.empleadoid IN (190,180,150)
GROUP BY l.libroid, l.nombre_libro;

-- Validación del informe de stock
SELECT * FROM CONTROL_STOCK_LIBROS;


-- =====================================================
-- CASO 3: MULTAS POR PRÉSTAMOS ATRASADOS
-- CONECTADO COMO: PRY2205_USER1
-- =====================================================

-- -----------------------------------------------------
-- 3.1 Vista VW_DETALLE_MULTAS
-- -----------------------------------------------------

CREATE OR REPLACE VIEW VW_DETALLE_MULTAS AS
SELECT
    p.prestamoid,
    a.nombre || ' ' || a.apaterno || ' ' || a.amaterno AS alumno,
    c.descripcion AS carrera,
    l.nombre_libro,
    (TRUNC(p.fecha_entrega) - TRUNC(p.fecha_termino)) AS dias_atraso,
    ROUND(
        l.precio * 0.03 *
        (TRUNC(p.fecha_entrega) - TRUNC(p.fecha_termino))
    ) AS multa
FROM prestamo p
JOIN alumno a   ON p.alumnoid  = a.alumnoid
JOIN carrera c  ON a.carreraid = c.carreraid
JOIN libro l    ON p.libroid   = l.libroid
WHERE p.fecha_entrega > p.fecha_termino;

-- Validación de la vista
SELECT * FROM VW_DETALLE_MULTAS;


-- -----------------------------------------------------
-- 3.2 Optimización y plan de ejecución
-- -----------------------------------------------------

EXPLAIN PLAN FOR
SELECT * FROM VW_DETALLE_MULTAS;

SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY);

DECLARE
  v_cnt NUMBER;
BEGIN
  SELECT COUNT(*)
  INTO v_cnt
  FROM USER_INDEXES
  WHERE INDEX_NAME = 'IDX_PRESTAMO_FECHAS';

  IF v_cnt = 0 THEN
    EXECUTE IMMEDIATE
      'CREATE INDEX IDX_PRESTAMO_FECHAS
       ON PRESTAMO (fecha_termino, fecha_entrega)';
  END IF;
END;
/

EXPLAIN PLAN FOR
SELECT * FROM VW_DETALLE_MULTAS;

SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY);
