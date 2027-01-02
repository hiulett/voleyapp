// Dashboard tab screens - Progreso y Cuotas
// Diseño: DESIGN_DASHBOARD.md

import 'package:flutter/material.dart';

import '../../../app/theme.dart';

/// Pestaña de Progreso: estadísticas de jugadoras y equipos.
class DashboardProgressScreen extends StatelessWidget {
  const DashboardProgressScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              child: Text(
                'Progreso',
                style: Theme.of(context).textTheme.displaySm?.copyWith(
                  fontFamily: kHeadlineFont,
                  color: AppColors.ink,
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
              child: _PlayerHeader(name: 'Ana Demo', number: 10),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: Row(
                children: [
                  Expanded(
                    child: _StatCard(
                      label: 'Asistencias',
                      value: '85%',
                      barValue: 85,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _StatCard(
                      label: 'Intentos',
                      value: '24/30',
                      barValue: 80,
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: Container(
                height: 200,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: AppColors.hairline),
                ),
                child: Column(
                  children: [
                    Text(
                      'Rendimiento mensual',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontFamily: kBodyFont,
                        color: AppColors.ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Expanded(child: _MonthlyChart()),
                  ],
                ),
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 80)),
        ],
      ),
      bottomNavigationBar: _DashboardBottomNav(currentIndex: 2),
    );
  }
}

/// Pestaña de Cuotas: lista de cuotas pendientes.
class DashboardFeesScreen extends StatelessWidget {
  const DashboardFeesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              child: Text(
                'Cuotas',
                style: Theme.of(context).displayTextSm?.copyWith(
                  fontFamily: kHeadlineFont,
                  color: AppColors.ink,
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
              child: Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [AppColors.primaryContainer, AppColors.primary],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Column(
                  children: [
                    Text(
                      'Total pendiente',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontFamily: kBodyFont,
                        color: AppColors.inkOnPrimaryContainer,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'S/ 2,450',
                      style: Theme.of(context).textTheme.displaySm?.copyWith(
                        fontFamily: kHeadlineFont,
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                'Cuotas',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontFamily: kBodyFont,
                  color: AppColors.ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              child: Column(
                children: [
                  _FeeCard(
                    title: 'Cuota Octubre',
                    date: '31 Oct 2026',
                    amount: 'S/ 150',
                    status: 'Pendiente',
                    statusColor: AppColors.warning,
                  ),
                  const SizedBox(height: 12),
                  _FeeCard(
                    title: 'Cuota Noviembre',
                    date: '30 Nov 2026',
                    amount: 'S/ 150',
                    status: 'Pendiente',
                    statusColor: AppColors.warning,
                  ),
                  const SizedBox(height: 12),
                  _FeeCard(
                    title: 'Cuota Diciembre',
                    date: '31 Dic 2026',
                    amount: 'S/ 150',
                    status: 'Pagada',
                    statusColor: AppColors.success,
                  ),
                  const SizedBox(height: 12),
                  _FeeCard(
                    title: 'Inscripción 2027',
                    date: '15 Ene 2027',
                    amount: 'S/ 500',
                    status: 'Parcial',
                    statusColor: AppColors.tertiary,
                  ),
                ],
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 80)),
        ],
      ),
      bottomNavigationBar: _DashboardBottomNav(currentIndex: 3),
    );
  }
}

// Player Header
class _PlayerHeader extends StatelessWidget {
  const _PlayerHeader({required this.name, required this.number});

  final String name;
  final int number;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [AppColors.primary, AppColors.tertiary],
            ),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Center(
            child: Text(
              name.split(' ').map((e) => e[0]).take(2).join(),
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 20,
              ),
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontFamily: kBodyFont,
                  color: AppColors.ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                'Camiseta $number',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontFamily: kBodyFont,
                  color: AppColors.inkSoft,
                ),
              ),
            ],
          ),
        ),
        const Icon(Icons.edit, color: AppColors.ink),
      ],
    );
  }
}

// Stat Card
class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.barValue,
  });

  final String label;
  final String value;
  final int barValue;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.hairline.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontFamily: kBodyFont,
              color: AppColors.ink,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontFamily: kBodyFont,
              color: AppColors.inkSoft,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            height: 6,
            decoration: BoxDecoration(
              color: AppColors.ink.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(3),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: barValue / 100,
                backgroundColor: Colors.transparent,
                valueColor: const AlwaysStoppedAnimation<Color>(
                  AppColors.primary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// Monthly Chart
class _MonthlyChart extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final data = [40, 60, 35, 80, 55, 70, 45, 65, 75, 50, 60, 85];
    final max = 100;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: List.generate(
        6,
        (i) => Expanded(
          child: Column(
            children: [
              Container(
                width: 36,
                height: (data[i * 2] / max * 140).clamp(10, 140).toDouble(),
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(6),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${i * 2 + 1}',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontFamily: kBodyFont,
                  color: AppColors.inkSoft,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Fee Card
class _FeeCard extends StatelessWidget {
  const _FeeCard({
    required this.title,
    required this.date,
    required this.amount,
    required this.status,
    required this.statusColor,
  });

  final String title;
  final String date;
  final String amount;
  final String status;
  final Color statusColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontFamily: kBodyFont,
                    color: AppColors.ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  date,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontFamily: kBodyFont,
                    color: AppColors.inkSoft,
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                amount,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontFamily: kBodyFont,
                  color: AppColors.ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  status,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontFamily: kBodyFont,
                    color: statusColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// Dashboard Bottom Navigation
class _DashboardBottomNav extends StatelessWidget {
  const _DashboardBottomNav({required this.currentIndex});

  final int currentIndex;

  @override
  Widget build(BuildContext context) {
    return NavigationBar(
      selectedIndex: currentIndex,
      onDestinationSelected: (index) {
        // Navegación a otras pestañas se maneja en HomeScreen
      },
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.home_outlined),
          selectedIcon: Icon(Icons.home),
          label: 'Inicio',
        ),
        NavigationDestination(
          icon: Icon(Icons.calendar_month_outlined),
          selectedIcon: Icon(Icons.calendar_month),
          label: 'Agenda',
        ),
        NavigationDestination(
          icon: Icon(Icons.insights_outlined),
          selectedIcon: Icon(Icons.insights),
          label: 'Progreso',
        ),
        NavigationDestination(
          icon: Icon(Icons.receipt_long_outlined),
          selectedIcon: Icon(Icons.receipt_long),
          label: 'Cuotas',
        ),
      ],
    );
  }
}
