// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

/**
 * RegistroSubsidio
 * Prototipo de registro de subsidios para el Ministerio de Desarrollo
 * Productivo de la Isla Null. Solo para simulacion en Remix.
 *
 * Operaciones del dominio:
 * - Registrar subsidios.
 * - Consultar su informacion.
 * - Modificar los datos de un subsidio existente.
 * - Actualizar su estado.
 * - Almacenar observaciones de seguimiento asociadas a cada subsidio.
 *
 * Control de acceso (dos niveles):
 * - propietario: autoridad central del Ministerio (quien despliega).
 *   Unico que puede dar de alta/baja oficinas.
 * - oficinas: las distintas oficinas/delegaciones autorizadas a operar.
 *   Cada address representa a UNA oficina (no a un funcionario individual);
 *   la oficina conserva su identidad aunque rote el personal.
 *
 * Regla de responsabilidad:
 * - Cada subsidio queda a cargo de la oficina que lo registro (otorgadoPor).
 *   Solo esa oficina responsable (o la autoridad central) puede modificarlo,
 *   actualizar su estado o eliminarlo. Otras oficinas no pueden tocarlo.
 *
 * Decisiones de diseño:
 * - El estado vigente NO se guarda como campo; se deriva de la ultima
 *   Actualizacion del historial (unica fuente de verdad).
 * - Datos sensibles (telefono, nombre del emprendimiento) NO van en claro
 *   on-chain: se guarda solo su hash. El dato real vive off-chain en la BD
 *   del Ministerio. El hash sirve para verificar integridad (que el dato no
 *   haya sido alterado), no para leerlo.
 * - El CUIT SI va en claro: es informacion publica (las empresas, cooperativas
 *   y emprendimientos figuran en registros mercantiles/tributarios publicos),
 *   por lo que no compromete la privacidad del beneficiario.
 */
contract RegistroSubsidio {

    enum Estado { Activo, EnIncumplimiento, Finalizado, Eliminado }

    struct Subsidio {
        uint256 idSubsidio;
        uint256 fechaOtorgamiento;       // pasada por parametro (puede ser anterior a hoy)
        address otorgadoPor;             // oficina responsable del subsidio
        uint256 montoNules;
        uint256 cuitn;                   // CUITN: Clave Unica de Identificacion Null 
        uint8  rubro;
        bytes32 hashNombreEmprendimiento;// hash del nombre; dato real en BD off-chain
        bytes32 hashTelefono;            // hash del telefono; dato real en BD off-chain
        bool    existe;                  // patron de existencia (Ejercicio 5)
    }

    struct Actualizacion {
        uint256 timestamp;          // momento del cambio (block.timestamp)
        address modificadoPor;      // que oficina hizo el cambio (trazabilidad)
        Estado  nuevoEstado;
        uint256 idSubsidio;         // a que subsidio pertenece (referencia, no copia)
        bytes32  hashInforme;        // hash de la observacion; texto real off-chain
    }

    address public propietario;                  // autoridad central del Ministerio
    uint256 public constant COSTO = 500;         // wei requeridos para agregar

    mapping(address => bool)   public esOficina;     // oficinas autorizadas a operar
    mapping(address => string) public nombreOficina; // identidad legible de cada oficina

    mapping(uint256 => Subsidio) internal subsidios;
    mapping(uint256 => Actualizacion[]) internal historial;
    uint256[] internal ids;                      // para poder enumerar

    // EVENTOS (utiles para ver lo que pasa en Remix)
    event OficinaRegistrada(address indexed oficina, string nombre);
    event OficinaQuitada(address indexed oficina);
    event SubsidioAgregado(uint256 indexed id, uint256 cuitn, uint256 monto);
    event SubsidioModificado(uint256 indexed id);
    event SubsidioActualizado(uint256 indexed id, Estado nuevoEstado, bytes32 hashInforme);
    event SubsidioEliminado(uint256 indexed id);

    constructor() {
        propietario = msg.sender;
        esOficina[msg.sender] = true;              // la autoridad central tambien opera
        nombreOficina[msg.sender] = "Autoridad Central";
    }

    modifier soloPropietario() {
        require(msg.sender == propietario, "Solo la autoridad central");
        _;
    }

    modifier soloOficina() {
        require(esOficina[msg.sender], "No autorizado para operar");
        _;
    }

    /**
     * Solo la oficina que registro el subsidio, o la autoridad central, pueden
     * modificarlo/actualizarlo/eliminarlo. Tambien valida que el subsidio exista.
     */
    modifier soloOficinaResponsable(uint256 _id) {
        require(subsidios[_id].existe, "El subsidio no existe");
        require(
            msg.sender == subsidios[_id].otorgadoPor || msg.sender == propietario,
            "Solo la oficina responsable o la autoridad central"
        );
        _;
    }

    // ---- GESTION DE OFICINAS ----

    function registrarOficina(address _oficina, string calldata _nombre)
        external
        soloPropietario
    {
        require(_oficina != address(0), "Address invalida");
        require(!esOficina[_oficina], "Ya es una oficina registrada");
        esOficina[_oficina] = true;
        nombreOficina[_oficina] = _nombre;
        emit OficinaRegistrada(_oficina, _nombre);
    }

    function quitarOficina(address _oficina) external soloPropietario {
        require(esOficina[_oficina], "No es una oficina registrada");
        require(_oficina != propietario, "No se puede quitar a la autoridad central");
        esOficina[_oficina] = false;
        emit OficinaQuitada(_oficina);
    }

    // ---- OPERACIONES SOBRE SUBSIDIOS ----

    /**
     * REGISTRAR SUBSIDIO
     * Cobra COSTO en wei. Rechaza si no se paga o si el id ya existe.
     * El subsidio queda a cargo de la oficina que lo registra (msg.sender).
     * Crea el subsidio y registra la primera Actualizacion (estado Activo).
     */
    function agregarSubsidio(
        uint256 _id,
        uint256 _fechaOtorgamiento,
        uint256 _montoNules,
        uint256 _cuitn,
        uint8 _rubro,
        bytes32 _hashNombreEmprendimiento,
        bytes32 _hashTelefono,
        bytes32 _hashInformeInicial
    ) external payable soloOficina {
        require(msg.value >= COSTO, "Debe pagar el costo para agregar");
        require(!subsidios[_id].existe, "El subsidio ya existe");

        subsidios[_id] = Subsidio({
            idSubsidio: _id,
            fechaOtorgamiento: _fechaOtorgamiento,
            otorgadoPor: msg.sender,
            montoNules: _montoNules,
            cuitn: _cuitn,
            rubro: _rubro,
            hashNombreEmprendimiento: _hashNombreEmprendimiento,
            hashTelefono: _hashTelefono,
            existe: true
        });

        ids.push(_id);

        // Primera actualizacion: nacimiento del subsidio, estado Activo
        historial[_id].push(Actualizacion({
            timestamp: block.timestamp,
            modificadoPor: msg.sender,
            nuevoEstado: Estado.Activo,
            idSubsidio: _id,
            hashInforme: _hashInformeInicial
        }));

        emit SubsidioAgregado(_id, _cuitn, _montoNules);
    }

    /**
     * MODIFICAR SUBSIDIO
     * Corrige los datos editables de un subsidio existente.
     * Solo la oficina responsable (o la autoridad central) puede hacerlo.
     * No se puede cambiar el id (identidad) ni la oficina responsable.
     */
    function modificarSubsidio(
        uint256 _id,
        uint256 _fechaOtorgamiento,
        uint256 _montoNules,
        uint256 _cuitn,
        uint8 _rubro,
        bytes32 _hashNombreEmprendimiento,
        bytes32 _hashTelefono
    ) external soloOficinaResponsable(_id) {
        require(estadoActual(_id) != Estado.Eliminado, "El subsidio esta eliminado");

        Subsidio storage s = subsidios[_id];
        s.fechaOtorgamiento = _fechaOtorgamiento;
        s.montoNules = _montoNules;
        s.cuitn = _cuitn;
        s.rubro = _rubro;
        s.hashNombreEmprendimiento = _hashNombreEmprendimiento;
        s.hashTelefono = _hashTelefono;

        emit SubsidioModificado(_id);
    }

    /**
     * CONSULTAR SUBSIDIO
     * Lectura pura (view): no cuesta gas llamada desde afuera.
     */
    function verSubsidio(uint256 _id) external view returns (Subsidio memory) {
        require(subsidios[_id].existe, "El subsidio no existe");
        return subsidios[_id];
    }

    /**
     * ACTUALIZAR ESTADO / AGREGAR OBSERVACION DE SEGUIMIENTO
     * Agrega una Actualizacion al historial. El estado vigente es el ultimo.
     * El hashInforme documenta la observacion asociada al cambio.
     * Solo la oficina responsable (o la autoridad central).
     */
    function actualizarEstado(
        uint256 _id,
        Estado _nuevoEstado,
        bytes32 _hashInforme
    ) external soloOficinaResponsable(_id) {
        require(estadoActual(_id) != Estado.Eliminado, "El subsidio esta eliminado");

        historial[_id].push(Actualizacion({
            timestamp: block.timestamp,
            modificadoPor: msg.sender,
            nuevoEstado: _nuevoEstado,
            idSubsidio: _id,
            hashInforme: _hashInforme
        }));

        if (_nuevoEstado == Estado.Eliminado) {
            emit SubsidioEliminado(_id);
        } else {
            emit SubsidioActualizado(_id, _nuevoEstado, _hashInforme);
        }
    }

    // ---- FUNCIONES DE LECTURA AUXILIARES ----

    /**
     * Estado vigente = nuevoEstado de la ultima Actualizacion del historial.
     */
    function estadoActual(uint256 _id) public view returns (Estado) {
        require(subsidios[_id].existe, "El subsidio no existe");
        Actualizacion[] storage h = historial[_id];
        return h[h.length - 1].nuevoEstado;
    }

    /**
     * Devuelve todo el historial de cambios/observaciones de un subsidio.
     */
    function verHistorial(uint256 _id) external view returns (Actualizacion[] memory) {
        require(subsidios[_id].existe, "El subsidio no existe");
        return historial[_id];
    }

    /**
     * Cantidad de subsidios registrados (para enumerar).
     */
    function cantidadSubsidios() external view returns (uint256) {
        return ids.length;
    }

    function obtenerIdEnPosicion(uint256 _pos) external view returns (uint256) {
        require(_pos < ids.length, "Posicion fuera de rango");
        return ids[_pos];
    }

    /**
     * Permite a la autoridad central retirar el ETH acumulado por los costos.
     */
    function retirarFondos() external soloPropietario {
        payable(propietario).transfer(address(this).balance);
    }
}
