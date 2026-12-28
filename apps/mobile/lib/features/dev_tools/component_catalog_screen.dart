import 'package:material_ui/material_ui.dart';

import '../../core/design/design.dart';
import '../../l10n/app_localizations.dart';

/// Catálogo dos componentes em todos os estados, para revisão visual e golden tests. Ferramenta de desenvolvimento:
/// os textos são exemplos (não vão para o produto) e a tela só existe em builds de dev.
class ComponentCatalogScreen extends StatefulWidget {
  const ComponentCatalogScreen({this.initialMode = ThemeMode.system, super.key});

  final ThemeMode initialMode;

  @override
  State<ComponentCatalogScreen> createState() => _ComponentCatalogScreenState();
}

class _ComponentCatalogScreenState extends State<ComponentCatalogScreen> {
  late ThemeMode _mode = widget.initialMode;

  @override
  Widget build(BuildContext context) {
    final platformDark = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    final dark = _mode == ThemeMode.dark || (_mode == ThemeMode.system && platformDark);
    return Theme(
      data: dark ? TdThemes.dark() : TdThemes.light(),
      child: Builder(
        builder: (context) => Scaffold(
          appBar: AppBar(
            title: Text(AppLocalizations.of(context).devComponentsTitle),
            actions: [
              TdIconButton(
                key: const Key('catalog.theme'),
                icon: dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                semanticLabel: dark ? 'Tema claro' : 'Tema escuro',
                onPressed: () => setState(() => _mode = dark ? ThemeMode.light : ThemeMode.dark),
              ),
            ],
          ),
          body: const CatalogContent(),
        ),
      ),
    );
  }
}

/// Conteúdo do catálogo (separado para os golden tests).
class CatalogContent extends StatelessWidget {
  const CatalogContent({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = TdTheme.of(context).colors;
    final text = Theme.of(context).textTheme;
    Widget section(String title) => Padding(
      padding: const EdgeInsets.only(top: TdSpace.xxl, bottom: TdSpace.sm),
      child: Text(title, style: text.titleLarge),
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(TdSpace.screen, TdSpace.md, TdSpace.screen, TdSpace.huge),
      children: [
        const TdScreenHeader(title: 'Componentes', subtitle: 'Tokens e estados do design system.'),
        section('Tipografia'),
        Text('Large Title 34', style: text.displaySmall),
        Text('Title 28', style: text.headlineMedium),
        Text('Headline 22', style: text.headlineSmall),
        Text('Section 20', style: text.titleLarge),
        Text('Body 17', style: text.bodyLarge),
        Text('Secondary 15', style: text.bodyMedium?.copyWith(color: colors.textSecondary)),
        Text('Caption 13', style: text.bodySmall?.copyWith(color: colors.textSecondary)),
        section('Cores'),
        Wrap(
          spacing: TdSpace.xs,
          runSpacing: TdSpace.xs,
          children: [
            for (final (name, color) in [
              ('Primary', TdPalette.lime),
              ('Surface', colors.surface),
              ('Elevated', colors.surfaceElevated),
              ('Accent', colors.accentText),
              ('Success', colors.success),
              ('Warning', colors.warning),
              ('Error', colors.error),
            ])
              Column(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(TdRadius.small),
                      border: Border.all(color: colors.separator),
                    ),
                  ),
                  const SizedBox(height: TdSpace.xxs),
                  Text(name, style: text.bodySmall),
                ],
              ),
          ],
        ),
        section('Progresso'),
        const TdCard(highlighted: true, child: TdProgressBar(value: 0.4)),
        section('Botões'),
        TdPrimaryButton(label: 'Otimizar rota', onPressed: () {}),
        const SizedBox(height: TdSpace.sm),
        const TdPrimaryButton(label: 'Otimizando', onPressed: null, loading: true),
        const SizedBox(height: TdSpace.sm),
        const TdPrimaryButton(label: 'Desabilitado', onPressed: null),
        const SizedBox(height: TdSpace.sm),
        TdSecondaryButton(label: 'Adicionar parada', icon: Icons.add, onPressed: () {}),
        const SizedBox(height: TdSpace.sm),
        TdSecondaryButton(label: 'Excluir minha conta', destructive: true, onPressed: () {}),
        const SizedBox(height: TdSpace.sm),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TdTextButton(label: 'Esqueci a senha', onPressed: () {}),
            TdIconButton(icon: Icons.more_horiz, semanticLabel: 'Mais opções', onPressed: () {}),
          ],
        ),
        section('Campos'),
        const TdTextField(label: 'E-mail', hint: 'voce@exemplo.com', keyboardType: TextInputType.emailAddress),
        const SizedBox(height: TdSpace.md),
        const TdTextField(label: 'CEP', errorText: 'CEP incompleto: informe os 8 dígitos.'),
        const SizedBox(height: TdSpace.md),
        const TdPasswordField(label: 'Senha'),
        const SizedBox(height: TdSpace.md),
        const TdTextField(label: 'Desabilitado', enabled: false),
        section('Lista agrupada'),
        TdGroupedSection(
          header: 'Veículo',
          footer: 'Usado para estimar o custo por quilômetro.',
          children: [
            TdSettingsTile(icon: Icons.two_wheeler, title: 'Tipo', value: 'Motocicleta', onTap: () {}),
            TdSettingsTile(
              icon: Icons.local_gas_station_outlined,
              title: 'Combustível',
              value: 'Gasolina',
              onTap: () {},
            ),
            TdSettingsTile(icon: Icons.logout, title: 'Sair da conta', destructive: true, onTap: () {}),
          ],
        ),
        const SizedBox(height: TdSpace.lg),
        TdGroupedSection(
          header: 'Aparência',
          children: [
            TdChoiceTile(title: 'Igual ao sistema', selected: true, onTap: () {}),
            TdChoiceTile(title: 'Escuro', selected: false, onTap: () {}),
            TdSwitchTile(icon: Icons.vibration, title: 'Vibração ao tocar', value: true, onChanged: (_) {}),
          ],
        ),
        section('Feedback'),
        const TdInlineMessage.success('Rota otimizada: 3,2 km a menos.'),
        const SizedBox(height: TdSpace.sm),
        const TdInlineMessage.warning('2 endereços precisam de revisão.'),
        const SizedBox(height: TdSpace.sm),
        const TdInlineMessage.error('Sem conexão com o servidor.'),
        const SizedBox(height: TdSpace.xl),
        const Center(child: TdLoadingIndicator(label: 'Calculando a rota…')),
        const SizedBox(height: TdSpace.xl),
        TdErrorView(message: 'Não foi possível carregar suas rotas.', onRetry: () {}),
        section('Sobreposições'),
        TdSecondaryButton(
          label: 'Abrir diálogo',
          onPressed: () => showTdConfirmDialog(
            context,
            title: 'Remover parada?',
            message: 'As encomendas desta parada voltam para a revisão.',
            confirmLabel: 'Remover',
            cancelLabel: 'Cancelar',
            destructive: true,
          ),
        ),
        const SizedBox(height: TdSpace.sm),
        TdSecondaryButton(
          label: 'Abrir painel inferior',
          onPressed: () => showTdBottomSheet<void>(
            context,
            builder: (context) => Padding(
              padding: const EdgeInsets.fromLTRB(TdSpace.screen, 0, TdSpace.screen, TdSpace.screen),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Rua das Flores, 120', style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: TdSpace.xxs),
                  Text(
                    '2 encomendas · Parada 4 de 18',
                    style: TextStyle(color: TdTheme.of(context).colors.textSecondary),
                  ),
                  const SizedBox(height: TdSpace.xl),
                  TdPrimaryButton(label: 'Entregue', onPressed: () => Navigator.of(context).pop()),
                  const SizedBox(height: TdSpace.sm),
                  TdSecondaryButton(label: 'Não entregue', onPressed: () => Navigator.of(context).pop()),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
