%% GEOTHERMAL HEATING VIABILITY MODEL (HEATING ONLY, 3 SITES)
% Ground-source heat pump vs gas boiler for Boise, Twin Falls, Idaho Falls.
% [n] = source listed at the bottom of this file.  ASSUMPTION = my estimate.
% Payback = Inf means NEVER (no payback); break-even = NaN means NONE.
clear; clc; close all;

%% 1. INPUTS (given values)

% Sites (every list below is in this order: Boise, Twin Falls, Idaho Falls)
site_name     = ["Boise", "Twin Falls", "Idaho Falls"];
ground_temp_C = [12.0, 9.7, 7.0];   % deg C, mean annual air temp = ground temp 

% Electricity energy charges ($/kWh, energy charge only, no demand charge)
idaho_power_summer_rate = 0.050908; % Idaho Power Schedule 9
idaho_power_winter_rate = 0.049875; % Idaho Power Schedule 9
idaho_falls_rate        = 0.0465;   % Idaho Falls Power commercial schedule 

% Reference building (same at every site): school / institutional
Q_heating               = 200;      % kW, middle of the 100-300 kW range 
full_load_hours_heating = 1500;     % hours/yr   ASSUMPTION

% Ground and heat pump
extraction_rate = 45;               % W/m, "average" ground (moist soil / soft rock) 
T_hot           = 45;               % deg C, hydronic loop temperature   ASSUMPTION
second_law_eff  = 0.45;             % COP_actual / COP_Carnot   ASSUMPTION
                                    % gives COP 3.8 - 4.3, inside the typical 3.0 - 4.5 

% Costs
equipment_cost_per_kW = 1000;       % $/kW   ASSUMPTION (no Idaho source; all-in GHP cost
                                    % is about $3,700/kW with boreholes and other HVAC)
base_drilling_cost    = 60;         % $/m   ASSUMPTION (bare drilling $16-51/m)
drilling_cost_array   = [0 20 40 60 80 100 150];   % $/m, the parameter sweep
incentive_rate        = 0.30;       % fraction, Section 48 credit, confirm eligibility 
                                    % (worksheet suggests 0 as the conservative case)

% Baseline system: gas boiler
boiler_efficiency = 0.80;           % fraction, DOE minimum, commercial gas boiler 
gas_price_per_Mcf = 6.51;           % $ per thousand cubic feet, Idaho commercial, 2025
kWh_per_Mcf       = 304;            % kWh of gas energy per Mcf (about 1,037 Btu per ft^3)

% Constraints
max_depth_per_borehole = 150;       % m 
min_spacing            = 6;         % m 
target_payback_years   = 15;        % years   ASSUMPTION

%% 2. CONSTANTS, UNIT CONVERSIONS, AND DERIVED VALUES

W_per_kW        = 1000;             % watts in one kilowatt
kelvin_offset   = 273.15;           % K = deg C + 273.15
number_of_sites = numel(site_name);
number_of_drill = numel(drilling_cost_array);

T_hot_K       = T_hot + kelvin_offset;
ground_temp_K = ground_temp_C + kelvin_offset;   % one value per site

idaho_power_rate = (idaho_power_summer_rate + idaho_power_winter_rate) / 2;
electricity_rate = [idaho_power_rate, idaho_power_rate, idaho_falls_rate];  % $/kWh
gas_price        = gas_price_per_Mcf / kWh_per_Mcf;                         % $/kWh of gas

equipment_cost = Q_heating * equipment_cost_per_kW;      % $, same at every site
heating_energy = Q_heating * full_load_hours_heating;    % kWh/yr, same at every site

% Input checks
if any(ground_temp_C < -273.15) || any([Q_heating, full_load_hours_heating, ...
        extraction_rate, equipment_cost_per_kW, boiler_efficiency, gas_price_per_Mcf, ...
        kWh_per_Mcf, max_depth_per_borehole, min_spacing, target_payback_years, ...
        drilling_cost_array, electricity_rate] < 0)
    error('An input is negative.');
end
if any(T_hot_K <= ground_temp_K)
    error('T_hot must be higher than every ground temperature.');
end
base_col = find(drilling_cost_array == base_drilling_cost);
if isempty(base_col)
    error('base_drilling_cost must be one of the values in drilling_cost_array.');
end

%% 3. SWEEP LOOP AND CALCULATIONS IN ORDER

% One value per site (per-site results)
COP_heating      = zeros(1, number_of_sites);
W_heating        = zeros(1, number_of_sites);
Q_ground_extract = zeros(1, number_of_sites);
L                = zeros(1, number_of_sites);
N                = zeros(1, number_of_sites);
footprint        = zeros(1, number_of_sites);
geo_cost         = zeros(1, number_of_sites);
baseline_cost    = zeros(1, number_of_sites);
annual_savings   = zeros(1, number_of_sites);
break_even_drilling_cost = nan(1, number_of_sites);   % NaN = NONE

% One value per site and drilling cost (rows = sites, columns = sweep values)
net_installed_cost = zeros(number_of_sites, number_of_drill);
payback            = zeros(number_of_sites, number_of_drill);   % Inf = NEVER
viable             = false(number_of_sites, number_of_drill);

for i = 1:number_of_sites

    % Heat pump performance
    COP_carnot     = T_hot_K / (T_hot_K - ground_temp_K(i));
    COP_heating(i) = second_law_eff * COP_carnot;

    % Energy balance (kW)
    W_heating(i)        = Q_heating / COP_heating(i);
    Q_ground_extract(i) = Q_heating - W_heating(i);

    % Borehole length (m), number of boreholes, footprint (m^2)
    L(i) = Q_ground_extract(i) * W_per_kW / extraction_rate;
    N(i) = ceil(L(i) / max_depth_per_borehole);
    rows    = ceil(sqrt(N(i)));
    columns = ceil(N(i) / rows);
    footprint(i) = (columns - 1) * min_spacing * (rows - 1) * min_spacing;

    % Annual operating cost ($/yr)
    geo_cost(i)       = heating_energy / COP_heating(i) * electricity_rate(i);
    baseline_cost(i)  = heating_energy / boiler_efficiency * gas_price;
    annual_savings(i) = baseline_cost(i) - geo_cost(i);

    % Optimization: break-even drilling cost ($/m)
    if annual_savings(i) <= 0
        break_even_drilling_cost(i) = NaN;      % NONE
    else
        affordable_cost = annual_savings(i) * target_payback_years / (1 - incentive_rate);
        break_even_drilling_cost(i) = (affordable_cost - equipment_cost) / L(i);
        if break_even_drilling_cost(i) < 0
            break_even_drilling_cost(i) = NaN;  % NONE
        end
    end

    % Parameter sweep: drilling cost ($/m)
    for j = 1:number_of_drill
        drilling_cost = drilling_cost_array(j);
        installed_cost = equipment_cost + L(i) * drilling_cost;
        net_installed_cost(i, j) = installed_cost * (1 - incentive_rate);
        if annual_savings(i) <= 0
            payback(i, j) = Inf;                % NEVER
        else
            payback(i, j) = net_installed_cost(i, j) / annual_savings(i);
        end
        viable(i, j) = isfinite(payback(i, j)) && (payback(i, j) <= target_payback_years);
    end
end

%% 4. OUTPUTS

% Base-case column = the sweep value where drilling_cost = base_drilling_cost
% (base_col was found in the input checks)

% FIGURE 1: PAYBACK VS DRILLING COST (one line per site, every sweep value)
figure(1);
plot(drilling_cost_array, payback', '-o', 'LineWidth', 1.5); hold on;
yline(target_payback_years, 'k--', 'Target payback');
hold off; grid on;
xlabel('Drilling cost ($/m)'); ylabel('Simple payback (years)');
title('Payback vs drilling cost'); legend(site_name, 'Location', 'northwest');

% FIGURE 2: ANNUAL OPERATING COST (grouped bars, base case)
figure(2);
bar(categorical(site_name, site_name), [geo_cost; baseline_cost]');
ylabel('Annual heating cost ($/yr)');
title('Annual operating cost: heat pump vs gas boiler');
legend({'Geothermal heat pump', 'Gas boiler'}, 'Location', 'northwest'); grid on;

% FIGURE 3: WHERE THE HEAT COMES FROM (stacked bars, base case)
figure(3);
bar(categorical(site_name, site_name), [Q_ground_extract; W_heating]', 'stacked');
ylabel('Heat delivered (kW)');
title('Where the heat comes from');
legend({'Heat from ground', 'Electricity to heat pump'}, 'Location', 'southoutside'); grid on;

% PRINT results for each site (base case)
for i = 1:number_of_sites
    fprintf('\n--- %s ---\n', site_name(i));
    fprintf('COP_heating               : %.2f\n', COP_heating(i));
    fprintf('Borehole length L         : %.0f m\n', L(i));
    fprintf('Number of boreholes N     : %d\n', N(i));
    fprintf('Footprint                 : %.0f m^2\n', footprint(i));
    fprintf('Net installed cost        : $%.0f\n', net_installed_cost(i, base_col));
    fprintf('Geothermal operating cost : $%.0f/yr\n', geo_cost(i));
    fprintf('Gas boiler operating cost : $%.0f/yr\n', baseline_cost(i));
    fprintf('Annual savings            : $%.0f/yr\n', annual_savings(i));
    if isinf(payback(i, base_col))
        fprintf('Payback                   : NEVER\n');
    else
        fprintf('Payback                   : %.1f years\n', payback(i, base_col));
    end
    if viable(i, base_col), v = 'yes'; else, v = 'no'; end
    fprintf('Viable (<= %d years)      : %s\n', target_payback_years, v);
    if isnan(break_even_drilling_cost(i))
        fprintf('Break-even drilling cost  : NONE\n');
    else
        fprintf('Break-even drilling cost  : $%.1f/m\n', break_even_drilling_cost(i));
    end
end

%% OPTIONAL: NPV AND LCOH (base case)

discount_rate      = 0.05;   % fraction per year   ASSUMPTION
project_life_years = 30;     % years   ASSUMPTION

for i = 1:number_of_sites
    NPV = -net_installed_cost(i, base_col);
    geo_cost_PV = 0;
    energy_PV   = 0;
    for year = 1:project_life_years
        discount_factor = 1 / (1 + discount_rate)^year;
        NPV         = NPV + annual_savings(i) * discount_factor;
        geo_cost_PV = geo_cost_PV + geo_cost(i) * discount_factor;
        energy_PV   = energy_PV + heating_energy * discount_factor;
    end
    LCOH_geo      = (net_installed_cost(i, base_col) + geo_cost_PV) / energy_PV;  % $/kWh
    LCOH_baseline = baseline_cost(i) / heating_energy;                            % $/kWh
    fprintf('\n%s: NPV = $%.0f, LCOH geothermal = $%.4f/kWh, LCOH gas = $%.4f/kWh\n', ...
        site_name(i), NPV, LCOH_geo, LCOH_baseline);
end
