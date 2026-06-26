# solidityPractice

Prácticas de Solidity desarrolladas y probadas en [Remix IDE](https://remix.ethereum.org).

## Contratos

| Archivo | Descripción |
| --- | --- |
| [`contracts/1_Subsidio.sol`](contracts/1_Subsidio.sol) | `RegistroSubsidio`: registro de subsidios con control de acceso de dos niveles (propietario / operadores), historial de estados como única fuente de verdad y manejo de datos sensibles vía hash off-chain. |

## Cómo trabajar con esto

1. Abrir [remix.ethereum.org](https://remix.ethereum.org).
2. Importar este repositorio (o clonarlo y usar el plugin de Remix / `remixd`).
3. Compilar el contrato con Solidity `^0.8.0`.
4. Desplegar desde la pestaña **Deploy & Run Transactions** (entorno *Remix VM* para pruebas locales).

### Notas de uso de `RegistroSubsidio`

- Quien despliega es el **propietario** y queda registrado también como operador.
- `agregarSubsidio` es `payable` y exige `COSTO` (500 wei) en el campo *Value*.
- El estado vigente de un subsidio se deriva de la última entrada del historial; no hay un campo de estado mutable.
- Los teléfonos se guardan como `bytes32` (hash); el dato real vive off-chain.

## Estructura

```text
contracts/        Contratos Solidity
prettierrc.json   Formato de código
remix.config.json Configuración del workspace de Remix
```
