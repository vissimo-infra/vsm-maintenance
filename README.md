# Remover Evertrack (Meeta Solutions)

Pacote MSI que a TI da Víssimo usa para remover o Evertrack (MeetaInstaller, msag, mssmag e ScreenMonitor, da Meeta Solutions) dos notebooks Windows, distribuído pela gestão de dispositivos do Google Workspace.

## O que o MSI faz

1. Copia os scripts para `C:\Program Files\Vissimo\RemoverEvertrack`.
2. Cria a tarefa agendada `\Vissimo\RemoverEvertrack` (conta SYSTEM), que roda 1 minuto depois e a cada inicialização até a remoção terminar.
3. O script `remover-evertrack.ps1`:
   - desativa as tarefas da Meeta (que reinstalam os apps a cada 10 minutos) e para o serviço `MeetaService`;
   - roda os desinstaladores oficiais (`unins000.exe /VERYSILENT`), sem senha;
   - limpa tarefas, serviço, pastas, atalhos, entradas de registro e regras de firewall que sobrarem, **apenas itens da Meeta**;
   - grava o log em `C:\ProgramData\RemoverEvertrack\` e informa o resultado (REMOVIDO, JA_LIMPO ou PARCIAL) para a planilha interna de acompanhamento;
   - apaga a própria tarefa quando termina com sucesso.

Em máquina sem Evertrack, o resultado é `JA_LIMPO` e nada é alterado.

A partir da 1.2.1 o pacote não aparece em "Programas e Recursos" (ARPSYSTEMCOMPONENT) e substitui sozinho a 1.2.0 onde ela foi instalada.

## Arquivos

| Arquivo | Para quê |
|---|---|
| `RemoverEvertrack-1.2.1.msi` | O pacote que o Google Admin baixa e instala (versão atual) |
| `RemoverEvertrack-1.2.0.msi` | Versão anterior, aparecia em "Programas e Recursos" (não usar) |
| `remover-evertrack.ps1` | Script de remoção (aceita `-Simular` para só listar o que faria) |
| `agendar.ps1` | Chamado pelo MSI para criar a tarefa agendada |
| `RemoverEvertrack.wxs` | Fonte do MSI (WiX / wixl) |
| `levantamento-meeta.ps1` | Levantamento somente leitura do que a Meeta instalou numa máquina |

SHA256 do MSI 1.2.1: `D4257E30B74454B9B2346BFF6EC1F4404BA123A275CBAD8060DF317EB8159E2F`

O endereço da planilha de acompanhamento não fica neste repositório: ele é passado ao MSI pela propriedade `WEBHOOK`, na configuração do Google Admin.
