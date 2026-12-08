import 'package:driveit_project/config/supabase_environment_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('P0 unbound, unknown and DEV targets fail closed for Play', () {
    for (final ref in [
      '',
      'viqngnjfgknpxtoapzcg',
      'jidyfemjzztlwjmijndx',
      'INVALID',
    ]) {
      expect(
        SupabaseEnvironmentPolicy.permits(
          applicationId: 'com.osaracx.driveit',
          url: 'https://$ref.supabase.co',
          approvedProdProjectRef: ref,
        ),
        isFalse,
      );
    }
    expect(
      SupabaseEnvironmentPolicy.permits(
        applicationId: 'com.osaracx.driveit',
        url:
            'https://${SupabaseEnvironmentPolicy.verifiedExistingProdProjectRef}.supabase.co',
      ),
      isFalse,
    );
    expect(
      SupabaseEnvironmentPolicy.permits(
        applicationId: 'com.osaracx.driveit',
        url: 'https://aaaaaaaaaaaaaaaaaaaa.supabase.co',
      ),
      isFalse,
    );
    expect(
      SupabaseEnvironmentPolicy.permits(
        applicationId: 'com.example.driveit_project',
        url:
            'https://${SupabaseEnvironmentPolicy.verifiedExistingProdProjectRef}.supabase.co',
      ),
      isFalse,
    );
  });

  test('Play permits only the exact HTTPS explicitly bound project', () {
    const id = 'com.osaracx.driveit';
    const verifiedRef =
        SupabaseEnvironmentPolicy.verifiedExistingProdProjectRef;
    expect(
      SupabaseEnvironmentPolicy.permits(
        applicationId: id,
        url: 'https://$verifiedRef.supabase.co',
        approvedProdProjectRef: verifiedRef,
      ),
      isTrue,
    );
    expect(
      SupabaseEnvironmentPolicy.permits(
        applicationId: id,
        url: 'https://aaaaaaaaaaaaaaaaaaaa.supabase.co',
        approvedProdProjectRef: 'aaaaaaaaaaaaaaaaaaaa',
      ),
      isTrue,
    );
    for (final url in [
      'https://viqngnjfgknpxtoapzcg.supabase.co',
      'http://$verifiedRef.supabase.co',
      'https://$verifiedRef.supabase.co.evil.test',
      'https://$verifiedRef.supabase.co/other',
      'https://$verifiedRef.supabase.co?redirect=https://evil.test',
    ]) {
      expect(
        SupabaseEnvironmentPolicy.permits(
          applicationId: id,
          url: url,
          approvedProdProjectRef: verifiedRef,
        ),
        isFalse,
      );
    }
  });

  test(
    'existing developer configuration stays available without PROD routing',
    () {
      expect(
        SupabaseEnvironmentPolicy.permits(
          applicationId: 'com.example.driveit_project',
          url: 'https://viqngnjfgknpxtoapzcg.supabase.co',
        ),
        isTrue,
      );
    },
  );

  test('strict DEV rejects PROD, unknown packages and malformed targets', () {
    const id = 'com.example.driveit_project';
    expect(
      SupabaseEnvironmentPolicy.permits(
        applicationId: id,
        url: 'https://viqngnjfgknpxtoapzcg.supabase.co',
        strictDev: true,
      ),
      isTrue,
    );
    for (final url in [
      'https://${SupabaseEnvironmentPolicy.verifiedExistingProdProjectRef}.supabase.co',
      'http://viqngnjfgknpxtoapzcg.supabase.co',
      'https://viqngnjfgknpxtoapzcg.supabase.co.evil.test',
      '',
    ]) {
      expect(
        SupabaseEnvironmentPolicy.permits(
          applicationId: id,
          url: url,
          strictDev: true,
        ),
        isFalse,
      );
    }
    expect(
      SupabaseEnvironmentPolicy.permits(
        applicationId: 'unknown',
        url: 'https://viqngnjfgknpxtoapzcg.supabase.co',
        strictDev: true,
      ),
      isFalse,
    );
    expect(
      SupabaseEnvironmentPolicy.permits(
        applicationId: 'com.osaracx.driveit',
        url:
            'https://${SupabaseEnvironmentPolicy.verifiedExistingProdProjectRef}.supabase.co',
        strictDev: true,
      ),
      isFalse,
    );
    expect(
      SupabaseEnvironmentPolicy.permits(
        applicationId: 'com.example.driveit_project.isolated_test',
        url: 'https://viqngnjfgknpxtoapzcg.supabase.co',
        strictDev: true,
      ),
      isTrue,
    );
    expect(
      SupabaseEnvironmentPolicy.permits(
        applicationId: 'com.example.driveit_project.isolated_test',
        url:
            'https://${SupabaseEnvironmentPolicy.verifiedExistingProdProjectRef}.supabase.co',
        strictDev: true,
      ),
      isFalse,
    );
    expect(
      SupabaseEnvironmentPolicy.permits(
        applicationId: 'com.example.driveit_project.isolated_test',
        url: 'https://viqngnjfgknpxtoapzcg.supabase.co',
      ),
      isFalse,
    );
  });
}
