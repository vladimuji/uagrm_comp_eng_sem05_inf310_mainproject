"""
URL configuration for config project.

The `urlpatterns` list routes URLs to views. For more information please see:
    https://docs.djangoproject.com/en/6.1/topics/http/urls/
Examples:
Function views
    1. Add an import:  from my_app import views
    2. Add a URL to urlpatterns:  path('', views.home, name='home')
Class-based views
    1. Add an import:  from other_app.views import Home
    2. Add a URL to urlpatterns:  path('', Home.as_view(), name='home')
Including another URLconf
    1. Import the include() function: from django.urls import include, path
    2. Add a URL to urlpatterns:  path('blog/', include('blog.urls'))
"""
from django.contrib import admin
from django.urls import path
from logistics.views import BaseView, TreeView, GraphView, HeapView, MapView, TicTacToeView
# from logistics.views.api_views import TreeOperationView, ExpressionTreeView, GraphDataView
from logistics.views.api_views import (
    TreeOperationView, ExpressionTreeView, GraphDataView,
    GameCreateView, GameDetailView, GameMoveView,
)
from logistics.views.system_views import RestoreDatabaseView
from django.contrib.auth import views as auth_views
from logistics.views.dashboard_views import (
    DashboardView,
    CargoServicesView,
    PaymentsView,
    CustomersView,
    DriversView,
    CarOwnersView,
    StaffView,
    VehiclesView,
    ZonesView,
    CitiesView,
    RoutesView,
    RouteMapView,
    ServiceStatusesView,
    PaymentMethodsView,
    AuditLogView,
)
from logistics.views.dashboard_api_views import (
    DashboardKpisApiView,
    FleetAvailabilityApiView,
    PendingBalancesApiView,
    RevenueByMonthApiView,
    ServicesByTypeApiView,
    RecentServicesApiView,
)
from logistics.views.cargo_services_api_views import (
    CargoServiceListCreateApiView,
    CargoServiceDetailApiView,
    CargoServiceAssignDriverApiView,
    CargoServiceChangeStatusApiView,
    CargoServiceKpisApiView,
    UnassignedCargoServicesApiView,
    SimpleCustomersApiView,
    CargoServiceZonesApiView,
    CargoServiceStatusesApiView,
    ServiceStatusKpisApiView,
    ServiceStatusFlowApiView,
    AvailableDriversApiView,
    SuggestedCargoServicePriceApiView,
    CargoServiceCountByStatusApiView,
)
from logistics.views.payments_api_views import (
    PaymentReceiptListCreateApiView,
    PaymentReceiptDetailApiView,
    PaymentKpisByMethodApiView,
    CargoServicesWithBalanceApiView,
    PaymentRevenueVariationApiView,
    PaymentMethodsForReceiptApiView,
    PaymentMethodCatalogApiView,
    PaymentMethodDetailApiView,
    PaymentMethodKpisApiView,
)
from logistics.views.user_contacts_api_views import (
    UserMobilesApiView,
    UserAddressesApiView,
)
from logistics.views.customers_api_views import CustomersApiView, CustomerKpisApiView
from logistics.views.drivers_api_views import (
    DriversApiView,
    DriverKpisApiView,
    UnassignedCarsApiView,
)
from logistics.views.car_owners_api_views import (
    CarOwnersApiView,
    CarOwnerKpisApiView,
)
from logistics.views.staff_api_views import (
    StaffApiView,
    StaffKpisApiView,
    StaffNodesApiView,
)
from logistics.views.cars_api_views import (
    CarsApiView,
    CarKpisApiView,
    CarOwnerOptionsApiView,
    CarDriverAssignmentApiView,
    CarDriverUnassignmentApiView,
)
from logistics.views.zones_api_views import (
    ZonesApiView,
    ZoneKpisApiView,
    ZoneCoverageTypesApiView,
)
from logistics.views.nodes_api_views import (
    NodesApiView,
    ListedNodesApiView,
    NodeKpisApiView,
    NodeListedApiView,
)
from logistics.views.routes_api_views import (
    RoutesApiView,
    RouteKpisApiView,
    ActiveRouteAlertsApiView,
    EdgeLockApiView,
    OptimalRouteApiView,
)
from logistics.views.audit_log_api_views import (
    AuditLogListApiView,
    AuditLogKpisApiView,
    AuditLogUsersApiView,
    AuditLogDetailApiView,
    AuditLogExportApiView,
)
from logistics.views.api_views import (
    TreeOperationView, ExpressionTreeView, GraphDataView,
    GameCreateView, GameDetailView, GameMoveView, GraphDemoView,
)

urlpatterns = [
    path('', BaseView.as_view(), name='home'),
    path('base/', BaseView.as_view()),
    path('trees/', TreeView.as_view(), name='trees'),
    path('graphs/', GraphView.as_view(), name='graphs'),
    path('heaps/', HeapView.as_view(), name='heaps'),
    path('admin/', admin.site.urls),

    # expression tree -> ephemeral, no DB, no 'kind'
    path('api/trees/expression/', ExpressionTreeView.as_view(), name='expression-tree-api'),
    
    # avl / bst / bway / mway -> DB-backed CRUD-ish endpoint
    path('api/trees/<str:kind>/', TreeOperationView.as_view(), name='tree-api'),
 
    path('system/restore/<str:token>/', RestoreDatabaseView.as_view(), name='restore-db'),

    path('map/', MapView.as_view(), name='map'),
    path('api/graph/', GraphDataView.as_view(), name='graph-api'),
    path('api/graphs/<str:kind>/', GraphDemoView.as_view(), name='graph-demo-api'),

    # For the TicTacToe Game
    path('tictactoe/', TicTacToeView.as_view(), name='tictactoe'),
    path('api/game/', GameCreateView.as_view(), name='game-create'),
    path('api/game/<int:game_id>/', GameDetailView.as_view(), name='game-detail'),
    path('api/game/<int:game_id>/move/', GameMoveView.as_view(), name='game-move'),

    # Dashboard datasets are served by SQL Server stored procedures/functions.
    path('api/dashboard/kpis/', DashboardKpisApiView.as_view(), name='dashboard-kpis-api'),
    path('api/dashboard/fleet-availability/', FleetAvailabilityApiView.as_view(), name='dashboard-fleet-availability-api'),
    path('api/dashboard/pending-balances/', PendingBalancesApiView.as_view(), name='dashboard-pending-balances-api'),
    path('api/dashboard/revenue-by-month/', RevenueByMonthApiView.as_view(), name='dashboard-revenue-by-month-api'),
    path('api/dashboard/services-by-type/', ServicesByTypeApiView.as_view(), name='dashboard-services-by-type-api'),
    path('api/dashboard/recent-services/', RecentServicesApiView.as_view(), name='dashboard-recent-services-api'),

    # Cargo-service operations are backed by SQL Server procedures/functions.
    path('api/operations/cargo-services/', CargoServiceListCreateApiView.as_view(), name='cargo-service-list-create-api'),
    path('api/operations/cargo-services/kpis/', CargoServiceKpisApiView.as_view(), name='cargo-service-kpis-api'),
    path('api/operations/cargo-services/unassigned/', UnassignedCargoServicesApiView.as_view(), name='cargo-service-unassigned-api'),
    path('api/operations/cargo-services/customers/', SimpleCustomersApiView.as_view(), name='cargo-service-customers-api'),
    path('api/operations/cargo-services/zones/', CargoServiceZonesApiView.as_view(), name='cargo-service-zones-api'),
    path('api/operations/cargo-services/statuses/', CargoServiceStatusesApiView.as_view(), name='cargo-service-statuses-api'),
    path('api/catalogs/service-statuses/', CargoServiceStatusesApiView.as_view(), name='service-status-catalog-api'),
    path('api/catalogs/service-statuses/kpis/', ServiceStatusKpisApiView.as_view(), name='service-status-kpis-api'),
    path('api/catalogs/service-statuses/flow/', ServiceStatusFlowApiView.as_view(), name='service-status-flow-api'),
    path('api/operations/cargo-services/drivers/available/', AvailableDriversApiView.as_view(), name='cargo-service-drivers-available-api'),
    path('api/operations/cargo-services/suggest-price/', SuggestedCargoServicePriceApiView.as_view(), name='cargo-service-suggest-price-api'),
    path('api/operations/cargo-services/count-by-status/', CargoServiceCountByStatusApiView.as_view(), name='cargo-service-count-by-status-api'),
    path('api/operations/cargo-services/<int:service_id>/', CargoServiceDetailApiView.as_view(), name='cargo-service-detail-api'),
    path('api/operations/cargo-services/<int:service_id>/assign-driver/', CargoServiceAssignDriverApiView.as_view(), name='cargo-service-assign-driver-api'),
    path('api/operations/cargo-services/<int:service_id>/status/', CargoServiceChangeStatusApiView.as_view(), name='cargo-service-change-status-api'),

    # Payment-method catalog is managed through SQL Server procedures.
    path('api/catalogs/payment-methods/', PaymentMethodCatalogApiView.as_view(), name='payment-method-catalog-api'),
    path('api/catalogs/payment-methods/kpis/', PaymentMethodKpisApiView.as_view(), name='payment-method-kpis-api'),
    path('api/catalogs/payment-methods/<int:payment_method_id>/', PaymentMethodDetailApiView.as_view(), name='payment-method-detail-api'),

    # Payment receipts and summaries are backed by SQL Server.
    path('api/operations/payments/', PaymentReceiptListCreateApiView.as_view(), name='payment-receipt-list-create-api'),
    path('api/operations/payments/kpis-by-method/', PaymentKpisByMethodApiView.as_view(), name='payment-kpis-by-method-api'),
    path('api/operations/payments/revenue-variation/', PaymentRevenueVariationApiView.as_view(), name='payment-revenue-variation-api'),
    path('api/operations/payments/services-with-balance/', CargoServicesWithBalanceApiView.as_view(), name='payment-services-with-balance-api'),
    path('api/operations/payments/methods/', PaymentMethodsForReceiptApiView.as_view(), name='payment-methods-for-receipt-api'),
    path('api/operations/payments/<int:receipt_number>/', PaymentReceiptDetailApiView.as_view(), name='payment-receipt-detail-api'),

    # Multi-value user contacts are managed through SQL Server procedures.
    path('api/people/users/<int:user_id>/mobiles/', UserMobilesApiView.as_view(), name='user-mobiles-api'),
    path('api/people/users/<int:user_id>/addresses/', UserAddressesApiView.as_view(), name='user-addresses-api'),

    # Customer directory and lifecycle endpoints.
    path('api/people/customers/', CustomersApiView.as_view(), name='customers-api'),
    path('api/people/customers/kpis/', CustomerKpisApiView.as_view(), name='customer-kpis-api'),
    path('api/people/customers/<int:customer_id>/', CustomersApiView.as_view(), name='customer-detail-api'),

    # Driver directory and lifecycle endpoints.
    path('api/people/drivers/', DriversApiView.as_view(), name='drivers-api'),
    path('api/people/drivers/kpis/', DriverKpisApiView.as_view(), name='driver-kpis-api'),
    path('api/people/drivers/cars/unassigned/', UnassignedCarsApiView.as_view(), name='driver-unassigned-cars-api'),
    path('api/people/drivers/<int:driver_id>/', DriversApiView.as_view(), name='driver-detail-api'),

    # Truck-owner directory and lifecycle endpoints.
    path('api/people/car-owners/', CarOwnersApiView.as_view(), name='car-owners-api'),
    path('api/people/car-owners/kpis/', CarOwnerKpisApiView.as_view(), name='car-owner-kpis-api'),
    path('api/people/car-owners/<int:car_owner_id>/', CarOwnersApiView.as_view(), name='car-owner-detail-api'),

    # Staff directory and lifecycle endpoints.
    path('api/people/staff/', StaffApiView.as_view(), name='staff-api'),
    path('api/people/staff/kpis/', StaffKpisApiView.as_view(), name='staff-kpis-api'),
    path('api/people/staff/nodes/', StaffNodesApiView.as_view(), name='staff-nodes-api'),
    path('api/people/staff/<int:staff_id>/', StaffApiView.as_view(), name='staff-detail-api'),

    # Fleet vehicle operations are backed by SQL Server.
    path('api/fleet/cars/', CarsApiView.as_view(), name='car-list-create-api'),
    path('api/fleet/cars/kpis/', CarKpisApiView.as_view(), name='car-kpis-api'),
    path('api/fleet/cars/owners/', CarOwnerOptionsApiView.as_view(), name='car-owner-options-api'),
    path('api/fleet/cars/<str:plate>/assign-driver/', CarDriverAssignmentApiView.as_view(), name='car-assign-driver-api'),
    path('api/fleet/cars/<str:plate>/unassign-driver/', CarDriverUnassignmentApiView.as_view(), name='car-unassign-driver-api'),
    path('api/fleet/cars/<str:plate>/', CarsApiView.as_view(), name='car-detail-api'),

    # Geographic zones are managed through SQL Server procedures.
    path('api/geography/zones/', ZonesApiView.as_view(), name='zone-list-create-api'),
    path('api/geography/zones/kpis/', ZoneKpisApiView.as_view(), name='zone-kpis-api'),
    path('api/geography/zones/coverage-types/', ZoneCoverageTypesApiView.as_view(), name='zone-coverage-types-api'),
    path('api/geography/zones/<int:zone_id>/', ZonesApiView.as_view(), name='zone-detail-api'),

    # Geographic nodes/cities and listed-city selectors.
    path('api/geography/nodes/', NodesApiView.as_view(), name='node-list-create-api'),
    path('api/geography/nodes/listed/', ListedNodesApiView.as_view(), name='listed-nodes-api'),
    path('api/geography/nodes/kpis/', NodeKpisApiView.as_view(), name='node-kpis-api'),
    path('api/geography/nodes/<int:node_id>/listed/', NodeListedApiView.as_view(), name='node-listed-api'),
    path('api/geography/nodes/<int:node_id>/', NodesApiView.as_view(), name='node-detail-api'),

    # Directed routes/edges and optimal route calculations.
    path('api/geography/routes/', RoutesApiView.as_view(), name='route-list-create-api'),
    path('api/geography/routes/kpis/', RouteKpisApiView.as_view(), name='route-kpis-api'),
    path('api/geography/routes/alerts/', ActiveRouteAlertsApiView.as_view(), name='route-alerts-api'),
    path('api/geography/routes/calculate/', OptimalRouteApiView.as_view(), name='route-calculate-optimal-api'),
    path('api/geography/routes/<int:origin_node>/<int:destination_node>/locked/', EdgeLockApiView.as_view(), name='route-lock-api'),
    path('api/geography/routes/<int:origin_node>/<int:destination_node>/', RoutesApiView.as_view(), name='route-detail-api'),

    # Audit-log data and exports are staff-only.
    path('api/system/audit-log/', AuditLogListApiView.as_view(), name='audit-log-list-api'),
    path('api/system/audit-log/kpis/', AuditLogKpisApiView.as_view(), name='audit-log-kpis-api'),
    path('api/system/audit-log/users/', AuditLogUsersApiView.as_view(), name='audit-log-users-api'),
    path('api/system/audit-log/export/', AuditLogExportApiView.as_view(), name='audit-log-export-api'),
    path('api/system/audit-log/<int:audit_log_id>/', AuditLogDetailApiView.as_view(), name='audit-log-detail-api'),

    # Authentication URLs
    path('login/', auth_views.LoginView.as_view(
        template_name='logistics/admin/login.html'), name='login'),
    path('logout/', auth_views.LogoutView.as_view(), name='logout'),
    path('dashboard/', DashboardView.as_view(), name='dashboard'),
    path('dashboard/operations/cargo-services/', CargoServicesView.as_view(), name='cargo-services'),
    path('dashboard/operations/payments/', PaymentsView.as_view(), name='payments'),
    path('dashboard/people/customers/', CustomersView.as_view(), name='customers'),
    path('dashboard/people/drivers/', DriversView.as_view(), name='drivers'),
    path('dashboard/people/car-owners/', CarOwnersView.as_view(), name='car-owners'),
    path('dashboard/people/staff/', StaffView.as_view(), name='staff'),
    path('dashboard/fleet/vehicles/', VehiclesView.as_view(), name='vehicles'),
    path('dashboard/geography/zones/', ZonesView.as_view(), name='zones'),
    path('dashboard/geography/cities/', CitiesView.as_view(), name='cities'),
    path('dashboard/geography/routes/', RoutesView.as_view(), name='routes'),
    path('dashboard/geography/route-map/', RouteMapView.as_view(), name='route-map'),
    path('dashboard/catalogs/service-statuses/', ServiceStatusesView.as_view(), name='service-statuses'),
    path('dashboard/catalogs/payment-methods/', PaymentMethodsView.as_view(), name='payment-methods'),
    path('dashboard/system/audit-log/', AuditLogView.as_view(), name='audit-log'),
]
