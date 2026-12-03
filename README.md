# VSM Maintenance

Pacote MSI da TI da Víssimo, distribuído pela gestão de dispositivos do Google Workspace, que remove o software da Meeta Solutions (Evertrack: MeetaInstaller, msag, mssmag e ScreenMonitor) dos notebooks Windows. O nome neutro é proposital: nada do pacote fica visível para o usuário.

## O que o MSI faz

1. Copia `init.ps1` e `maint.ps1` para `C:\ProgramData\VSM\Maint` e tranca a pasta (só SYSTEM e Administradores).
2. Cria a tarefa agendada `\VSM\Maint` (conta SYSTEM), que roda 1 minuto depois e a cada inicialização até concluir.
3. O `maint.ps1`:
   - desativa as tarefas da Meeta (que reinstalam os apps a cada 10 minutos) e para o serviço `MeetaService`;
   - roda os desinstaladores oficiais (`unins000.exe /VERYSILENT`), sem senha;
   - limpa tarefas, serviço, pastas, atalhos, registro, regras de firewall e exclusões do Defender que sobrarem, **apenas itens da Meeta**;
   - confere se sobrou algo e informa o resultado (REMOVIDO, JA_LIMPO ou PARCIAL) para a planilha interna de acompanhamento;
   - se terminou bem, se autodestrói: apaga a tarefa, os scripts, os logs e os restos de versões anteriores. Se ficar PARCIAL, mantém o log na pasta trancada e tenta de novo no próximo boot.

O pacote não aparece em "Programas e Recursos" nem em "Aplicativos instalados" (ARPSYSTEMCOMPONENT) e substitui sozinho as versões anteriores (mesmo UpgradeCode). O registro oculto do MSI fica no sistema para o Google não reinstalar; ao remover a configuração do Google Admin, ele sai também.

## Arquivos

| Arquivo | Para quê |
|---|---|
| `VSM-Maintenance-1.4.0.msi` | Pacote atual, usado pelo Google Admin |
| `maint.ps1` | Remoção (aceita `-Simular` para só listar o que faria) |
| `init.ps1` | Chamado pelo MSI: tranca a pasta e cria a tarefa agendada |
| `VSM-Maintenance.wxs` | Fonte do MSI (WiX / wixl) |
| `levantamento-meeta.ps1` | Levantamento somente leitura do que a Meeta instalou numa máquina |
| `RemoverEvertrack-*.msi`, `remover-evertrack.ps1`, `agendar.ps1`, `RemoverEvertrack.wxs` | Versões antigas (não usar) |

SHA256 do MSI 1.4.0: `6B83DAB79E7CC067A8D19B7133A433CC91E3AC7D3731ED1CAE3118E4883A768F`

O endereço da planilha de acompanhamento não fica neste repositório: ele é passado ao MSI pela propriedade `WEBHOOK`, na configuração do Google Admin.
