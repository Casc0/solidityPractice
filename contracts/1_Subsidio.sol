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
 * - Actualizar su estado.
 * - Almacenar observaciones de seguimiento asociadas a cada subsidio.
 *
 * Control de acceso (dos niveles):
 * - propietario: autoridad central del Ministerio (quien despliega).
 *   Unico que puede dar de alta/baja operadores.
 * - operadores: las distintas oficinas/funcionarios autorizados a operar
 *   (registrar subsidios y actualizar estados). No gestionan la lista de
 *   operadores.
 *
 * Decisiones de diseño:
 * - El estado vigente NO se guarda como campo; se deriva de la ultima
 *   Actualizacion del historial (unica fuente de verdad).
 * - Datos sensibles (telefono) NO van en claro on-chain: se guarda solo su
 *   hash. El dato real vive off-chain en la BD del Ministerio. El hash sirve
 *   para verificar integridad (que el dato no haya sido alterado).
 */
contract RegistroSubsidio {

    enum Estado { Activo, EnIncumplimiento, Finalizado, Eliminado }

    struct Subsidio {
        uint256 idSubsidio;
        uint256 fechaOtorgamiento;  // pasada por parametro (puede ser anterior a hoy)
        address otorgadoPor;        // address de la oficina que registro
        uint256 montoNules;
        uint256 cuitn;              // clave unica de identificacion tributaria null
        string  rubro;
        bytes32 hashTelefono;       // hash del telefono; dato real en BD off-chain
        bool    existe;             // patron de existencia (Ejercicio 5)
    }

    struct Actualizacion {
        uint256 timestamp;          // momento del cambio (block.timestamp)
        address modificadoPor;      // que oficina hizo el cambio (trazabilidad)
        Estado  nuevoEstado;
        uint256 idSubsidio;         // a que subsidio pertenece (referencia, no copia)
        string  hashInforme;        // hash de la observacion; texto real off-chain
    }

    address public propietario;                  // autoridad central del Ministerio
    uint256 public constant COSTO = 500;         // wei requeridos para agregar

    mapping(address => bool) public esOperador;  // oficinas autorizadas a operar

    mapping(uint256 => Subsidio) internal subsidios;
    mapping(uint256 => Actualizacion[]) internal historial;
    uint256[] internal ids;                      // para poder enumerar

    // EVENTOS (utiles para ver lo que pasa en Remix)
    event OperadorAgregado(address indexed operador);
    event OperadorQuitado(address indexed operador);
    event SubsidioAgregado(uint256 indexed id, uint256 cuitn, uint256 monto);
    event SubsidioActualizado(uint256 indexed id, Estado nuevoEstado, string hashInforme);
    event SubsidioEliminado(uint256 indexed id);

    constructor() {
        propietario = msg.sender;
        esOperador[msg.sender] = true;   // la autoridad central tambien opera
    }

    modifier soloPropietario() {
        require(msg.sender == propietario, "Solo la autoridad central");
        _;
    }

    modifier soloOperador() {
        require(esOperador[msg.sender], "No autorizado para operar");
        _;
    }

    // ---- GESTION DE OPERADORES ----

    function agregarOperador(address _op) external soloPropietario {
        require(_op != address(0), "Address invalida");
        require(!esOperador[_op], "Ya es operador");
        esOperador[_op] = true;
        emit OperadorAgregado(_op);
    }

    function quitarOperador(address _op) external soloPropietario {
        require(esOperador[_op], "No es operador");
        require(_op != propietario, "No se puede quitar a la autoridad central");
        esOperador[_op] = false;
        emit OperadorQuitado(_op);
    }

    // ---- OPERACIONES SOBRE SUBSIDIOS ----

    /**
     * REGISTRAR SUBSIDIO
     * Cobra COSTO en wei. Rechaza si no se paga o si el id ya existe.
     * Crea el subsidio y registra la primera Actualizacion (estado Activo).
     */
    function agregarSubsidio(
        uint256 _id,
        uint256 _fechaOtorgamiento,
        uint256 _montoNules,
        uint256 _cuitn,
        string calldata _rubro,
        bytes32 _hashTelefono,
        string calldata _hashInformeInicial
    ) external payable soloOperador {
        require(msg.value >= COSTO, "Debe pagar el costo para agregar");
        require(!subsidios[_id].existe, "El subsidio ya existe");

        subsidios[_id] = Subsidio({
            idSubsidio: _id,
            fechaOtorgamiento: _fechaOtorgamiento,
            otorgadoPor: msg.sender,
            montoNules: _montoNules,
            cuitn: _cuitn,
            rubro: _rubro,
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
     */
    function actualizarEstado(
        uint256 _id,
        Estado _nuevoEstado,
        string calldata _hashInforme
    ) external soloOperador {
        require(subsidios[_id].existe, "El subsidio no existe");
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
